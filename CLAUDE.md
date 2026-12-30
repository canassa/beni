# beni

A compiler for an Elm-like language that emits JavaScript, written in Zig. It
keeps Elm's guarantees and error quality while being built for speed: flat
data-oriented IRs, per-file parallelism, and a resident daemon for incremental
rebuilds.

## Details about the project

- **Language**: Elm 0.19 with a short list of deliberate departures, all in
  [`language.md`](docs/design/language.md) §0. Two are large. There is **no
  automatic currying**: every call is saturated, function types are n-ary and
  written `Int, Int → Int`, and partial application is written `f a _`. And
  there **is static dispatch**, adopted 2026-09-18: a type's methods are the
  `pub` values of the module declaring it, `x.m a` calls one, a top-level
  annotation may carry `where a.compare : a, a → Order`, and `==` and `<` call
  the receiver type's `eq`/`compare`, derived when it declares none. Contract:
  [`static-dispatch-spike.md`](docs/design/static-dispatch-spike.md) — the file
  name is historical, the document is normative. A further departure is in progress:
  `schema` declarations have frontend support; their `Type` and `Encoded`
  members await checker support. [`schema.md`](docs/design/schema.md) owns the
  contract and open choices. Record alias and schema declaration bodies accept
  layout sugar for braces; their formatter always emits vertical layout
  (`language.md` §3–§4/§9, `schema.md` §2/A.5). **`::` is gone** (the owner,
  2026-10-01): lists are written, built and matched with brackets and a `…`
  spread — `[ x, …rest ]`, `[ …init, last ]`, `[ …a, …b ]`
  (`language.md` §6.8, *The list syntax*); `beni fmt --migrate-cons` rewrites
  old code. **Unicode notation** (the owner, 2026-10-01; landed 2026-10-02):
  `→ ← ≠ ≤ ≥ ▷ ◁ …` replace `-> <- /= <= >= |> <| ...`, a tuple type is
  `Int × String` (`a × b × c` a flat 3-tuple), and a column counts code
  points; both spellings are accepted and `beni fmt --to-unicode` converts ASCII
  code (`language.md` §12.7–§12.9). **`⊤` and `⊥`** (the owner, 2026-10-02;
  landed the same day): `⊤` is the unit type and its value — `log : String
  → ⊤`, `λ⊤ → e`, `key ⊤` — and `⊥` the empty type; `()` and prelude `Never` are
  accepted synonyms. An `if` whose `then` branch is `⊤` may leave out its `else`, and
  a `_ =` in front of a `⊤` is the warning `unit_discarded`: write the line
  as a statement. `beni fmt --to-unicode` converts spellings; `beni fmt --migrate-top` performs structural rewrites
  (`language.md` §12.10).
- **Target**: modern JavaScript, ES modules. `Int` is a double. **Beni is primarily a
  browser language, and the browser platform comes before Node** (the owner, 2026-09-19).
  Node is today's only platform because it is what the test harness needs, not because it is
  the goal: weigh every design choice — the fiber runtime's scheduler, output size, chunking,
  source maps, what `main` is — by what it does in a browser first.
- **Compiler**: written in Zig 0.17 and built with **Zorg**, the owner's fork of
  Zig 0.17 (github.com/canassa/zorg; the owner, 2026-12-30), pinned with Node 24
  by `flake.nix`; `direnv allow` puts both on `PATH`. The command is `zorg`,
  not `zig`: `zorg build gates`.
- **Budgets**: >250k LOC/s cold per core for checking, an 800 ms cold build for
  100k lines ([`fast-compiler.md`](docs/design/fast-compiler.md) §2).

## M0–M2 — complete

Token SoA, arenas, intern pool, benchmark harness and the determinism test; the
lexer, LL(k) parser with error recovery, BIR lowering and the formatter, all
parallel per file; then packages, the module graph, interfaces, the type store,
constrain/solve, exhaustiveness and DAG-parallel module checking.

## The checker rewrite (2026-09-24 — 2026-09-27)

Five reviews of the old checker found ~30 defects, half of them programs that
checked and then misbehaved, so the owner ordered a ground-up rewrite. The new
checker is `src/check/`; its
normative architecture is [`checker-v2.md`](docs/design/checker-v2.md), which
supersedes the parts of `checker.md` and `static-dispatch-spike.md` its notes
name. [`plans/checker-findings.md`](plans/checker-findings.md) catalogues every
defect, [`plans/checker-rewrite.md`](plans/checker-rewrite.md) holds the
rewrite's slices with an *As built* note each and §1.1's table of the old
checker's six root causes. Red fixtures for open findings live in `tests/pending/`, run by
`zorg build test-pending` (never by the gates); timing scenarios by
`test-pending-perf` and, once fixed, `test-perf`. Owner decisions D1–D16 and
their amendments are `checker-v2.md` §21–§21.1. Declaration order never
changes whether a program checks or what it prints (`ordering_test.zig`).

## M3 — in progress

**Schemas have frontend and checker support** (2026-09-22):
[`schema.md`](docs/design/schema.md) records the fork — an inspectable description
plus specialised top-level parse/print functions, both success and failure paths
compiled, each direction independently eliminated. Runtime composition uses
`core/Schema` compiled workers under the same engine-owned context contract and behavior tests.
Validation lowers to JsIr over raw host values, with no Value-ADT marshalling.
The parser accepts both brace and aligned declaration bodies, the formatter
emits nonempty record bodies and tagged variants as layout, and unresolved
schema plans survive in AST/BIR dumps and the frontend cache. The checker
resolves schema namespaces and both endpoint types, publishes
member/constructor schemes, and caches an immutable resolved plan.
`core/Schema` supplies the public type surface and, since 2026-10-02, the
compiled builder workers and inspection metadata (`schema.md` §5, A.14). **Since 2026-10-02 `build` compiles a `schema` declaration** to its own
parse and print (`schema.md` §6 *The specialised path*, §16 *As built — S4*): faster than the
library interpreter on every workload and ahead of Valibot, Zod and Effect, each direction
reachable on its own; schema `run/` fixtures execute compiled in dev and release against
independent expected answers. The interpreter and forced-library flag are removed (A.14). A.6 owns interface version 2, frontend artifact version 3 (now
version 4: a new token and a wider exposed row), cache entry version 2 (now version 3) and the
unhashed plan version 1. Remaining decisions lead the document; H4 remains open. The
incrementality-first schema work schema.md A.2–A.4 records has landed.

M3a emits JavaScript that runs, against the Node platform; M3b's tail-call loop,
its decision trees for pattern matching and its `?` have landed
([`backend.md`](docs/design/backend.md) §8, §7, §4); and M3c's first piece,
**reachability-driven dead code elimination**, has landed with it (§9,
`src/js/Reach.zig`) — an empty program went from 70 684 bytes in 19 files to
2 149 in 5, with `derived_bytes` exactly 0. **M3b's list in §1 is now spent**:
interpolation, tuples and record update worked in M3a, and `Int32` — the last
item, a language gap and not a codegen one — was built on 2026-09-19.
[`backend.md`](docs/design/backend.md) is the contract,
[`fast-compiler.md`](docs/design/fast-compiler.md) §13 the build order.

**M3c's first `--release` slice has landed** — §9's *The release optimiser*,
items 1, 2, 3 and 5: local dead bindings and single-use inlining
(`src/js/Opt.zig`), two namespaces of short names (`src/js/Rename.zig`),
compact printing and joined `const` runs (`src/js/Print.zig`). The flag is no
longer refused, and since 2026-10-15 neither is `--release --source-maps`
(`backend.md` §11.2). `bench/corpus` fell 126 436 → 55 593
raw and 21 840 → **15 017** brotli (−31%), `run/Dictionaries` 7 008 → 5 860
(−16%), the floor 835 → 789. **Development output did not move by one byte**,
which is what makes an `emit/` golden that changes a finding. The whole `run/`
corpus is built and run a SECOND time under the flag, 121 programs, +13 s of
`test-blackbox`; `emit/release/` is the golden directory for shape claims, and
the two builds print the same thing everywhere: `--release` keeps any unread
binding that may be impure or suspend (`language.md` §6). **`--release` refuses a build that reaches `Debug`** (the
owner's decision, 2026-09-19 — Elm's `--optimize` rule): `debug_in_release`,
exit 1, nothing written, the use sites named, so "a release build behaves
exactly as the development build does" holds with no exception and §9 *Item
4*'s "pin every field if `Debug` survives" is withdrawn. The corpus's release
second pass carries a hidden, test-only `--allow-debug`, because `Debug.log`
is its only instrument for evaluation order (24 of the 121 fixtures);
`tests/corpus/build/bad-release/` is the kind that does not pass it. **Specified 2026-11-05, not built: checked
builds** (the owner, #1988; every open decision taken the same day,
`language.md` §13.10). The sentence above changes: **`--release-safe`
behaves exactly as the development build does, and `--release` behaves the same
for every run in which no check fires**, for a program both builds accept and
apart from documented mode observations and resource limits (§13.1). Both
checked builds crash on `Int` overflow past `2⁵³−1`, on a `Float` `NaN` or
infinity used as an operand, on an integer division by zero and on a bad
internal index, and test scalar values at `Js.to`; `--release` inserts no
checks, and `--release-safe` refuses `Debug` too. **No public `--release-safe`
until the whole guarantee is built** (`backend.md` §16.8; #1985 is a
prerequisite). Contract: `language.md` §13 (what the guarantee is, and what it
does not catch), `backend.md` §16, `boundary.md` §4.3; runs:
[`research/126`](docs/design/research/126-checked-builds-hole-hunt.md).
**Item 4 has
landed** (2026-10-02, §9 *Item 4, taken up*): under `--release` record fields get
short names and constructor tags are integers, except where JavaScript can see them
(`boundary.md` §4, *What JavaScript may read of a beni value*). Still to come in M3c:
chunking (§10).

**The output tree's reserved names begin with `_`** (2026-09-21):
`_main.mjs`, `_core/` and `_platform/`. They were `main.mjs`, `core/` and
`platform/`, every one of them a name a module path can take — and the first was
a live defect, not a hazard: `Main.beni` emits `Main.mjs`, which on APFS and
NTFS IS `main.mjs`, so the entry shim overwrote the module and then imported
itself. 31 of 277 `test-blackbox` cases failed on darwin, all of them that. A
module name segment is an upper identifier, so `_` is the one region no module
can reach; `output_path_collision` is the backstop for the rest, folding every
path a build would write with ASCII lower-casing before the first byte is
written. A platform may now declare the entry file's name (`"entry"`, subject to
the same rule, `invalid_entry_file` otherwise), which finishes
[`boundary.md`](docs/design/boundary.md) §5.2's "declares … rather than
hardcoding". [`backend.md`](docs/design/backend.md) §2, *The output tree does
not depend on the file system's case sensitivity*.

**`core/Int32` has landed** (2026-09-19), the owner's decision taken: exact
32-bit work has its own type, total and wrapping, with `mul` on `Math.imul`
because a 32-bit product can exceed 2⁵³ and `Bitwise` alone therefore cannot
fake it. Only core may write `foreign` (rule 6), so if core did not ship
wrapping multiply nobody could add it. `*` is deliberately unavailable and
`==`/`<` are, through the module's own `pub eq`/`pub compare`; it is **not** in
the prelude, so `import Int32`. `language.md` §2.5 and Appendix A,
[`checker.md`](docs/design/checker.md) Appendix B's signature list,
[`backend.md`](docs/design/backend.md) §1 and §4. The emitter needed no change;
`tests/corpus/run/Int32Hash` writes FNV-1a, xorshift32 and murmur3's `fmix32`
in beni and checks them against published vectors.

**Markup runs** (2026-09-29): the markup lowering interface
(`src/markup/Interface.zig`, imported by a lowering as `beni_markup`;
[`boundary.md`](docs/design/boundary.md) §9.4–§9.5) and the `node`
platform's `ssr` lowering (`platforms/node/zig/`, runtime `Rt.beni` since 2026-11-03, `markup.js` before;
[`backend.md`](docs/design/backend.md) §15.6). A platform's Zig is compiled
into beni through a registry `build.zig` generates; `-Dplatform=<dir>` adds
one, and `test-blackbox` proves it with `tests/platforms/toy`. A program
renders a view with `Node.print (Ssr.render (view model))`.

**Markup runs in a page** (2026-09-29): the `browser` platform
(`platforms/browser/`) and its `dom` lowering, a port of dom-expressions'
client compiler to TEA — a kind per markup site that clones a template,
walks to its holes and patches each only when its value changed; rows
compiled in place for keyed and positional `For`, keyed `Show`, blocks for
markup that escapes, delegated events, `Html.map`, and Solid 2's microtask
render loop, all in one runtime file ([`backend.md`](docs/design/backend.md)
§15, its *As built* note). `main` is `Browser.program { init, update, view }`,
mounted at `document.body` unless `Browser.mountAt` names an element;
`Browser.programs` puts several on one page. `tests/corpus/browser/dom/` runs pages for it,
`emit/dom/` pins its shapes, and `tests/oracle/` compares its templates and
walks with dom-expressions' own output, every difference listed. The Elm
Architecture is the `browser-tea` platform layered on it, beni with no
JavaScript of its own: `Tea.sandbox`, and `Tea.element` whose `update` returns
`model × Cmd msg` — keyed commands run as fibers with Restart/Queue/Ignore/Concurrent
policies, subscriptions diffed once per render, after-render work — over `Browser.hosted`,
with `Time`, `Dom`, `Http` and window events (`boundary.md` §9.1, §9.8; pages in
`tests/corpus/browser/tea/`, whose driver has a virtual clock).
`--release` compacts hand-written JavaScript and keeps only the exports a build
imports (`backend.md` §9, `src/js/Minify.zig`): the empty mounted page is
1.4 kB brotli (`bench/size.mjs`'s `page` lines).

**`List` is a plain array** (the owner's decisions of 2026-10-01 and 2026-10-15; the trie went
on 2026-12-24 with #2585): a plain array, or a read-only O(1) view of a plain array's suffix for
a pattern's `rest`. `length` and indexed reads are O(1), and `List.push` and `[ …xs, x ]` are
amortised O(1). A writer handed a view first makes a plain array of it, so a view is never
written. **A list grows at its end** (the owner, 2026-10-11): `[ x, …xs ]` copies, and
prepending onto a loop accumulator is the warning `prepend_in_loop`. Every reader outside
`core/List` uses three facts — `length`, `Array.isArray`, a view's `$plain()` (the rename to
`$b`/`$o` and the end of `$plain()` are #3131); `++` on lists calls `List.append`. A loop that
walks its list with `[ x, …rest ]` reads it by an offset into its base array (scalar views,
`backend.md` §8). Contract: `backend.md` §4 *Lists are arrays*, *The representation: a plain
array* and *Every platform edits in place* (amended 2026-12-23), `language.md` §6.8; history and
measurements: `plans/list-arrays.md`, `ownership-checker.md` §30.

**The ownership checker** (`src/own/`; contract
[`ownership-kernel.md`](docs/design/ownership-kernel.md)) decides, for each write of a list, a
`Dict`, a `Set`, a record or a `Ref`'s contents, whether a later read can see the old value,
from named positive facts only. It is beni's only one: #2585 deleted v1 and v2 with their flags,
and `ownership-checker.md`, `ownership-v2.md` and `ownership-requirements.md` are history where
the kernel does not point into them. Its bar, two consecutive clean round sets of four blind
testers and one code reader on one head, was met on 2026-12-22
([`research/171`](docs/design/research/171-ownership-v3-the-soundness-bar.md)) and again on
`451ce8439f` (round sets U and V, 2026-12-27 and 28). The owner's rule (2026-10-15): **"no
'fallbacks', i want a proper implementation."**

- **Every build enforces** (`backend.md` §4, *Every platform edits in place*, amended
  2026-12-23): `check` and `build` judge every list, `Dict` and `Set` write on every chain that
  is not exempt, and with no platform. An accepted one edits in place. A refused one is a build
  error (exit 1) whose message names a `List.copy`, `Dict.copy`, `Set.copy` or `Record.copy`
  fix. There is no copying fallback and no `"lists"` manifest key. Record writes are judged, and
  written in place, only where the markup lowering takes a key's leaf fields (`browser-inline`)
  or under the hidden `--records-in-place`; elsewhere a record update is a spread until #3114.
- **Two exemptions** (`platform.Chain.copiesLists`): a chain whose markup lowering is
  `browser`'s `dom` (`browser`, `browser-tea`, or a platform layered on either) runs no checker
  and copies every write until #966 deletes them (the owner, 2026-12-23), so a loop that pushes
  is O(n²) there; and a test platform whose manifest says `"copyingOracle"`
  (`browser-reference`), which only `tests/platforms/` may hold. The test-only
  `--records-in-place` enforces on either.
- **Core is checked.** Core and the shipped platforms are walked when beni is built, into the
  checked core (kernel §7.1). A refused or limited list line there stops every build that loads
  the module; their accepted list, `Dict` and `Set` writes are in place, their record updates
  stay spreads (kernel §7).
- **Platform words are trusted** (the owner, 2026-12-24 and 2026-12-25), as a `foreign` row is:
  false words are the platform's defect, and the comparisons that refuse some
  (`false_ownership_word`) are an aid. Core's words are compared with its walk, and a miss is a
  defect of core. **The reserve rule:** outside core, a worded declaration whose beni body reaches
  JavaScript is refused, `worded_body_calls_javascript`; write it as a `foreign` with a sibling,
  or drop its words. A row whose one word is `entry` on its one record parameter is exempt: the
  program's entry judges it by the protocol (kernel §6 rule 10, *An `entry` row is not refused for
  it*).
- **`Dict` and `Set` are ordered**: entries in insertion order and a `Map` index in
  `core/Dict.js`, `Int` or `String` keys, `Dict.empty ⊤` a call; a fold of `n` inserts is O(n)
  (`backend.md` §4, *Ordered dictionaries*).
- **The reference leg.** The hidden `--sanitize-lists` and `--sanitize-records` are stale-read
  sanitisers: a read of a value that an accepted write made old traps. The gates run the
  `.sanitize-lists` fixtures; `zorg build test-sanitize-lists` and `test-records-in-place` run
  every `run/` program and `browser/inline/` page so (not gates). Big sweeps:
  `bench/ownership-sweeps/`.

**Landed inside M3**: static dispatch, whole — `where` clauses, dot-call,
well-known `eq`/`compare` with derivation, return-type dispatch, and `core/`
rewritten around them. It was built as a spike, measured
([`research/19`](docs/design/research/19-static-dispatch-spike-results.md)) and
adopted on 2026-09-18, reversing two `fast-compiler.md` §3.1 decisions.

**The no-currying change has landed**, in slices: the removal of `>>`/`<<`,
the `_` placeholder, the `let x <- e` bind, n-ary function types through the
parser, BIR, checker and backend — every emitted call is saturated and there is
no calling convention (`backend.md` §6) — and `core/` rewritten subject-first
with `▷` (then `|>`) flipped to pipe-first.

### Owed after the static-dispatch adoption

*Historical (the old checker these items describe was deleted on 2026-09-27; `checker-v2.md` covers the same ground).* Report 19 §14, items 1–5. **All five are done** (2026-09-18): the `foreign` arity rule is enforced as `boundary.md` §4's check 4
(A.84), the inferred-`where` suffix is capped at 64 constraints and an
unannotated declaration over the cap is `too_many_inferred_constraints`, which
bounds the n² with it —
[`static-dispatch-spike.md`](docs/design/static-dispatch-spike.md) §6.4, §10.11,
A.83 — and dead-code elimination has landed.

1. ~~**Dead-code elimination** (already M3c).~~ **Done**: it is
   [`backend.md`](docs/design/backend.md) §9's reachability elimination,
   `src/js/Reach.zig`, always on for every build. Derivation is still eager, so
   every type ships an `eq` and a `compare` whether or not anything calls them;
   what changed is that a build no longer WRITES the ones it cannot reach. The
   floor went from 70 684 bytes in 19 files to 2 149 in 5 and its
   `derived_bytes` from 3 159 to 0, so an output-size figure is no longer an
   upper bound. `--library` roots a build at its exported surface instead
   (§2), which is what `bench/corpus` and the `emit/` corpus are measured with.
2. ~~**An arity check for a `foreign` carrying a `where` clause**, or
   withdrawal of that combination.~~ **Done** (2026-09-18): it is
   [`boundary.md`](docs/design/boundary.md) §4's **check 4** — every
   `foreign`'s sibling export must take evidence count + declared arity
   parameters, a non-function `foreign` must export a value, and the two
   export forms whose parameter list cannot be counted (a bare name, a rest
   parameter) are refused. `foreign_arity_mismatch`; no JavaScript parser;
   every existing sibling passed unchanged
   ([`static-dispatch-spike.md`](docs/design/static-dispatch-spike.md) §5.2,
   §11, A.7, A.84).
3. ~~**The two `master` printer defects** report 19 §3.1 reproduces.~~ **Done**:
   a record truncated past 64 extension links prints `… | ` and
   stays open, and `<error>` never reaches an interface unreported — the cause
   was a 256-slot stack in the poisoned-type scan, not `Schemes.Writer.max_depth`
   as report 19 guessed (`checker.md` §7, §8.2).
4. ~~**A cap or a diagnostic for the inferred `where` suffix.**~~ **Done**: the
   cap is 64 and over it the declaration promotes nothing, so a promoted suffix
   is at most 64 clauses. The `ambiguous_method_receiver` warning is also on by
   default now, for the root package only (spec §6.4, §10.9, §10.11, A.83).
5. ~~**A position on the n² obligation count** of an unannotated chain.~~
   **Done**, and it is the same rule: dropping the set at the cap stops it
   feeding the next link, so a chain costs ⌈n/65⌉ diagnostics in linear time
   and memory instead of n(n+1)/2 constraints (spec §10.11).

M4 is the daemon and incrementality: its first part has landed, including
the on-disk cache and interface firewall; remaining incrementality work and the
daemon are still ahead ([`queue.md`](plans/queue.md), M4 rows). M5 is source
maps, code splitting and LSP. **Development source maps have landed** (2026-10-01,
`backend.md` §11.1, `src/js/SourceMap.zig`): a `.mjs.map` beside every emitted module, on by
default, `--no-source-maps` to drop them. **Release maps have landed** (2026-10-15, `backend.md`
§11.2): `--release --source-maps` writes one map for the hoisted file, or one per module under
`--library`; hand-written JavaScript stays unmapped. Code splitting and LSP have not started.

## Effects, and what blocked them

[`transparent-effects-proposal.md`](docs/design/transparent-effects-proposal.md)
is the live design argument: two inferred bits per function, a fiber runtime, no
surface syntax. It could not start until the no-currying change landed, because
effect flags have nowhere to live on a curried `{param, result}` chain.
[`research/17-platform-primitives.md`](docs/design/research/17-platform-primitives.md)
discharges its §10 item 0. A second constraint found there: the tail-call loop
had to land **before** effects, because it is what lets `List.foldl`/`foldr`
leave `foreign`, and until they did the proposal's own headline example
miscompiled. **Both have now landed**, and the proposal has had its spec pass:
[`plans/effects-plan.md`](plans/effects-plan.md) holds the slice plan; the owner took its
eight decisions on 2026-09-30 (§5). **Effects are being built**: the checker infers
both bits for every function (`src/check/Effects.zig`, `checker-v2.md` §26), and every
`foreign` declares its rung (`foreign pure|impure|suspends`). **The runtime spike has
landed** (proposal §16, [`research/44`](docs/design/research/44-effects-runtime-spike.md)): a
function that may suspend is emitted in a suspendable form — a comparison on the fast path, a
continuation handed to core's fiber runtime (`core/Task.beni`, written in beni over `Js` since 2026-10-02, with `Js.suspending` marking its one parking point; `plans/core-in-beni.md` step 2) when it parks — with a second body,
`name$s`, for a declaration whose callbacks may or may not suspend; code that cannot suspend is
emitted byte for byte as before. `Task` has `spawn`, `join`, `scope` and `bracket`; the `node` platform's `Io` has `run`, `sleep`
and `readFile`; a defect closes every root scope (`boundary.md` §9.8.14). **Core's `Log` has landed**
(2026-10-20, #358; proposal §17.11): five levels, `annotate`, `span`, `minimum`, `withSink`,
`setSink` and `logfmt`, with the context in the fiber's log-context slot; under `Io.run` a `node`
program writes one `logfmt` line per entry to standard error. `setMinimum` sets the program's
minimum (Cesar's decision, 2026-10-21, #551), and a page command's body keeps the log context of
the `update` arm that made it (#597), while a message's `update` always has the program's
(#818). **The bar is Effect v4
parity** (the owner, 2026-10-02): the ledger is [`research/48`](docs/design/research/48-effect-parity-ledger.md),
the contract `transparent-effects-proposal.md` §17, the slices `plans/effects-plan.md` §8. One
hazard survives in a new place: `List.eq`/`List.compare` are `foreign` with a
`where` clause, so their siblings are JavaScript loops calling beni evidence —
the shape `foldl` was — covered, since a well-known `eq` or `compare` is `sync`
(`boundary.md` §4).

## Building

```sh
zorg build gates           # the gate: test + test-blackbox + fmt-check + beni-fmt-check (rule 4)
zorg build                 # install ./zig-out/bin/beni (-Doptimize, Debug by default)
zorg build test            # unit tests
zorg build test-blackbox   # black-box suites and the corpus
zorg build fmt-check       # zorg fmt --check
zorg build beni-fmt-check  # .beni formatting is gated: beni fmt --check, exemptions in tests/fmt-exempt.txt
zorg build test-pending    # red fixtures of open findings (tests/pending/); not a gate
zorg build test-perf       # timing scenarios on a ReleaseFast beni; not a gate
zorg build test-browser    # the browser/ corpus in headless Chrome (nix develop .#browser); not a gate
zorg build test-workers    # the workers/ corpus under Miniflare (nix develop .#workers); not a gate, CI runs it
zorg build test-webgpu     # the browser/gpu/ corpus and browser/prerender/ pages marked _expected.webgpu, in headless Chrome on a real WebGPU adapter (nix develop .#browser); not a gate
zorg build gpu-bindings    # write the generated WebGPU modules from the pinned IDL; their staleness check is in test-blackbox
zorg build playground      # the playground site, beni as ReleaseSmall wasm -> zig-out/playground/ (docs/design/playground.md)
zorg build test-playground # that wasm against the native beni, byte for byte, on the corpus; not a gate, CI runs it
zorg build test-playground-page  # the playground in headless Chrome (nix develop .#browser); not a gate
zorg build test-pages      # the examples' site and its 404 stand-in at deep paths in headless Chrome (nix develop .#browser); not a gate, CI runs it
zorg build test-time-report  # where the gates' time goes -> plans/test-time-report.md
zorg build coverage        # lines of src/ the black-box tests reach -> zig-out/coverage/
zorg build fuzz            # random sweeps of the byte readers, lexer and parser; not a gate
zorg build test-bench      # the benchmarks' own tests; not a gate
zorg build bench -- --generate=100000   # per-phase throughput, ReleaseFast
zorg build --list-steps
```

Options: `-Dtest-filter=<text>` (tests whose name contains it),
`-Dcorpus=<text>` (corpus fixtures whose path contains it; matching nothing
fails), `zorg build test-blackbox-<file>` (one black-box file), `-Dllvm` (see
below), `-Dbackend=llvm|self_hosted` (the code generator of `zig-out/bin/beni`;
unset, Zorg picks self-hosted for Debug on x86-64 and LLVM otherwise). `gates`
refuses filters.

**Large batch sweeps run on GitHub's hosted runners**, not on the local machines:
`.github/workflows/sweep.yml`, dispatched from a throwaway `sweep/<lane>` branch, up
to 20 shards; how-to in `bench/ownership-sweeps/README.md`, *Sweeps on GitHub's runners*.

**Running the tests.** `zorg build gates` takes 4.5 to 6 minutes on a loaded
machine, with or without an edit: every black-box test runs again each time,
and the run hashes skip only Node ([`research/173`](docs/design/research/173-zorg-vs-zig-measured.md) §5). To iterate on one
failing test, use `-Dtest-filter` or `-Dcorpus`. Three habits:

- never run two full suites at once — they fight for the same cores;
- never re-run a green result to double-check it;
- read a failure from the log (`… > zig-out/gates.log 2>&1`), don't re-run it.

**Use the incremental watcher while you edit.** It is faster: a one-shot
`zorg build` after an edit under `src/` takes about 30 s on a loaded machine,
the watcher about 1.5 s once it has rebuilt twice (`research/173` §4). Start it once per worktree, in the background, and
leave it running:

```sh
mkdir -p zig-out
setsid zorg build -Dstable-generated -fincremental --watch > zig-out/watch.log 2>&1 &
echo $! > zig-out/watch.pid            # stop it with: kill -- -$(cat zig-out/watch.pid)
```

- Stop it by that process group. Do not use `pkill -f`: the pattern also
  matches your own shell and kills it.
- The first build takes about 10 s. The first edit after it can be slow to
  show up: wait for the first `Build Summary:` in the log before you edit.
- Each build prints one `Build Summary:` block. The log has no timestamps.
  After each edit, wait until the log has not grown for about 4 s. One edit
  gives two or three blocks: the real build, then one or two short extra
  builds, because the watcher sees the files the build itself writes under
  `.zig-cache/stable/`.
- Then read the last block. `compile exe beni … success` means
  `./zig-out/bin/beni` is new. **A failed build keeps the old binary**, which
  is easy to take for a good one: look for `error:` with
  `grep -n 'error:' zig-out/watch.log | tail`.
- `./zig-out/bin/beni version` prints a build id that changes with every
  change to `src/`, `core/` or `platforms/`. It is the quick proof that the
  binary is the new one.
- `-Dstable-generated` is necessary. Without it, `--watch -fincremental`
  installs a beni that keeps the first build's build id, embedded core and
  platforms after every edit (`fast-compiler.md` §8).
- The watcher builds only the installed Debug `beni`. It does not run tests.
  The gate is still one-shot `zorg build gates`, with no `--watch`.
- Run one watcher per worktree, and stop it (kill the process) when you are
  done. Do not run the gates while it builds: they fight for the same cores.
- Incremental compilation is experimental in Zorg, as in Zig 0.17. If a build gives an
  error or a behaviour that you cannot explain, stop the watcher, run a
  one-shot `zorg build` and compare before you believe it.
- Restart the watcher after you edit `build.zig`, and when
  `./zig-out/bin/beni version` fails (`Exec format error`) or the watcher stops
  reacting to edits. Never use `-fincremental` in CI or for a binary that ships.

**Zorg, never upstream `zig`.** Every dev shell puts `zorg` on `PATH` (except on Intel macOS, which has
no Zorg release and so no compiler in the shells) and no
`zig` (the `compare` shell adds one, for Roc's build only). Zorg is Zig 0.17
with backports and fixes, so Zig's documentation and std apply; its binary is
`zorg`, its library `lib/zorg`, and it reads `ZORG_*` variables and no `ZIG_*`
one. Never build beni with an upstream `zig`: on an AArch64 host, Zig 0.17's
self-hosted AArch64 backend uses all the memory and the machine stops (OOM),
and it does not have Zorg's x86_64 fixes. When you capture `nix develop`'s
output, ignore its `… has maximum number of links` lines.

**Which beni the tests run.** A ReleaseSafe beni built by Zorg's self-hosted
backend (`zig-out/safe/bin/`): it compiles in about 33 s, keeps debug info, and
every safety check fires. It is 2.4 to 2.9 times slower than an LLVM
ReleaseSafe beni, which does not repay an LLVM build per edit (`research/173`). Invariant checks in `src/` are gated on
`std.debug.runtime_safety`, never on `builtin.mode == .Debug`. `-Dllvm`
builds the same compiler with LLVM (`zig-out/safe-llvm/bin/`), the code users
get: about 7 minutes and 6 GB to compile after an edit here, which no flag
shortens. Run `zorg build gates -Dllvm` when a change could make the two code
generators disagree (safety checks, undefined-behaviour-shaped code, layouts,
atomics, recursion depth), before a release, or when the owner asks.
`-Dllvm` also builds the two compilers with no threads that `wasm_test.zig`
runs (the native one and the `wasm32-wasi` one, `playground.md` §6) with LLVM:
three LLVM ReleaseSafe compiles, which run in parallel and each hold an LLVM
compile's memory, so check `free -g` first. `test-perf` and `bench` always
time a ReleaseFast LLVM beni. Quote no timing from a self-hosted beni: a
self-hosted ReleaseFast one is 2.6 to 3.1 times slower than LLVM's, by a factor
that changes with the workload, so use it only to screen a change quickly. A
sweep of more than about 700 programs repays an LLVM ReleaseSafe build
(`-Doptimize=ReleaseSafe -Dbackend=llvm`); a smaller one uses the tests' beni.

**The safety allocator is off by default** (the owner, 2026-11-01: "I don't see a
reason to turn on the safety allocator unless we are running into memory
issues"). Every beni, the tests' ReleaseSafe one included, runs on
`std.heap.smp_allocator` (`c_allocator` with libc, `wasm_allocator` on wasm),
chosen in `src/main.zig`, not by the build mode as `std/start.zig` would. The
safety allocator cost 15-20% of CPU (#1586). `-Dsafe-allocator=true` turns it
on in every beni the build makes, to debug memory issues: it catches leaks,
double frees and use-after-free. Run `zorg build gates -Dsafe-allocator=true`
for that.

**Zorg's two caches.** Each worktree keeps its own LOCAL cache, `.zig-cache`.
Never share one between git worktrees: a worktree was handed a stale binary
built from another worktree's sources (commit `bfc234325`). Zorg's GLOBAL cache
holds the build runner, compiler-rt, the ZIR of Zorg's library, each module's
generated `builtin.zig` and fetched packages by their hash, and no file of a
worktree. No build step may put a file of the worktree into it: that is a path
with the base `.global_cache`, as in `b.graph.path(.global_cache, …)`. So
every worktree of beni shares one global cache: every dev shell in `flake.nix`,
and so direnv, sets `ZORG_GLOBAL_CACHE_DIR` to
`${XDG_CACHE_HOME:-~/.cache}/zorg-beni`. In a shared default directory,
another project's Nix build of Zig 0.17.0 evicted beni's build runner and
compiler-rt, and the next build compiled them again for 1 to 3 minutes (#161);
Zorg's own default, `~/.cache/zorg`, is the Zorg project's. The shells keep a
value that is set already, and CI sets `~/.cache/zorg`, the path its cache
entries hold. Outside a dev shell, set the variable yourself. `flake.nix`'s
`zorgGlobalCache` has the full argument.

**Every test has a 120-second wall-clock hang guard**, including each corpus
case independently. A timeout fails with the test or case name. It kills hangs;
performance belongs to `test-perf` and `bench`, outside the gates.
`zorg build gates` runs on macOS and hosts without hardware performance counters
as well as Linux. Test binaries use the ordinary native target by default.

**Node runs only on unverified JavaScript.** Each program a test runs has a
digest: a SHA-256 of its emitted output, its expected result and the Node
version (and, for a page, the DOM, the driver and the steps). The digests of
the runs that passed live in a cache outside git — one empty file per digest
in the directory `BENI_RUN_HASH_DIR` names; the dev shells set
`~/.cache/beni-run-hashes`, one directory for every worktree, and empty
means no cache. When a program's digest is there, Node is skipped; otherwise
the program runs, and a run that exits as expected and matches its golden
writes its digest. A run that fails writes nothing. Nothing is committed and
nothing records on demand — there is no `test-run-hashes` and no
`BENI_RUN_HASHES` (the owner, 2026-10-23, #875): after a change to the
emitter, the runtime, `core/`, a golden or an expected output, or a Node
upgrade, the affected programs run once, and the gates print a line saying
how many did. CI runs on GitHub's hosted runners (`ubuntu-latest`, the owner,
2026-12-22) and keeps the directory in `actions/cache`, saved only by a run on
master and restored into every run under a key that hashes the test harness
too; a pull request saves nothing (`tests/blackbox/run_hash.zig`).
A branch that changes the harness runs with a `BENI_RUN_HASH_DIR` of its
own, because one directory serves every worktree.

**Programs in a page** are `tests/corpus/browser/`: a program built for the
`tests/platforms/page` test platform (or a platform of its own), loaded into
a DOM, driven by a `.steps` script of clicks, input and keys, and compared as
a transcript of the page after each step. The gates run it under happy-dom
in Node — one vendored, checksummed file, `tests/browser/happy-dom.mjs`, no
network — with run hashes like `run/`'s; `zorg build test-browser` runs the
same fixtures in headless Chrome, every page every time, with no run hash
(the owner, 2026-10-28). Every `browser/tea/` and `browser/inline/` page's
development build is fuzzed against its release build, and the page is also a
value-fuzz case unless the `no-value-fuzz.txt` beside it names it with a reason (the owner, 2026-10-28; `browser/inline/`
since #2803). The page fuzzer and the value-fuzz cases
run under happy-dom in the gates and not in Chrome (the owner, 2026-11-09,
#2340). On Linux, run it as `nix develop .#browser
-c zorg build test-browser`. The shell's Chromium is the flake's own, and it
ignores the caller's `LD_LIBRARY_PATH`. Thus a host library directory on
that path, such as an `alsa-lib` for a newer glibc, cannot stop it. A
directory that holds glibc's own libraries stops the shell's programs before
Chromium starts, and no wrapper can prevent that. `nix build
.#checks.x86_64-linux.browser-chromium` checks the shell's Chromium. Use
`-Dchrome=` only where nixpkgs has no Chromium. `tests/corpus/README.md` has
the script language and the known differences between the two DOMs.

**Coverage** (`zorg build coverage`, x86-64 Linux, about 4 s plus a two-minute
instrumented LLVM compile after an edit) reports the lines the black-box tests
reach in `zig-out/coverage/summary.md` and `lcov.info`
(`nix develop .#coverage` has `genhtml`). A red line is untested; a green line
only ran — no test necessarily checked it. Details: `tests/coverage.zig`.

**The Lean ownership proofs** (`proofs/ownership/`, Lean 4.29.1, `nix develop
.#ownership`) are outside the gates. **CI checks them only on demand** (the
owner, 2026-11-09): no push, pull request or nightly run checks them. To check
them, run the `ci` workflow by hand with the `lean` input:
`gh workflow run ci.yml --ref <branch> -f lean=true`. Do this for any change to
`proofs/ownership/`, `flake.nix`, `flake.lock` or a `.gitattributes` file, and
say in the pull request that you did. CI's `lean` job then runs
`scripts/audit.sh HEAD` (the independent audit of a clean export),
then `lake build` (the kernel check and the in-build axiom audit). The audit
runs first, because an `#eval` in an audited module runs during `lake build`
and can rewrite the audit files; after the build, the job fails when the build
changed or added a file that git does not ignore. Otherwise the job skips its
steps and passes, because `check` needs it. The job runs the
pull request's own audit files, so it does not catch a pull request that
weakens them: #263 adds `.github/CODEOWNERS`, which names the owner for them,
and when the ruleset on `master` requires a review from code owners, such a
change needs the owner's review. The audit builds its export from nothing and
never reads a `.lake` it did not build; once every check passed, it hands that
build to the checkout (`scripts/audit.sh HEAD .lake`), so `lake build` there
replays it instead of building the proofs a second time (#738). A warm
`lake build` alone can miss a `sorry` (#255), and an `export-ignore` can
remove a file from the audit's export (#262). The audit, 404 to 776 s
on a GitHub runner, is the floor of a job of 8 to 14 minutes. The
job does not run `lake exe ownership ci` (#259). `proofs/ownership/README.md`,
*CI*.

`beni dump --stage=tokens|ast|bir|types|interface` is the window into every
phase, and the dumps are corpus-tested, so they are outputs rather than
internals.

## The critical rules

### 1. The design documents are normative — specify before writing

`docs/design/` is not commentary. Where the code and a document disagree, that
is a bug in one of them, and the document usually wins. Every milestone here was
specified before it was written, and the one time that discipline slipped — the
2026-09-14 no-currying decision left in `fast-compiler.md` as a "pending spec
change" — nothing downstream of it could be implemented at all.

Read the contract for a phase before its code:
[`frontend.md`](docs/design/frontend.md),
[`checker.md`](docs/design/checker.md) with [`checker-v2.md`](docs/design/checker-v2.md) (normative for `src/check/` since the rewrite),
[`backend.md`](docs/design/backend.md),
[`boundary.md`](docs/design/boundary.md), and
[`ownership-kernel.md`](docs/design/ownership-kernel.md) for `src/own/`. Static dispatch cuts across all four
and has its own:
[`static-dispatch-spike.md`](docs/design/static-dispatch-spike.md). The four
point into it at each section it extends; the detail lives there, once.
Schemas have the same cross-cutting contract in
[`schema.md`](docs/design/schema.md), with pointers from the language, checker,
backend and boundary contracts; its open decisions must be settled before the
dependent implementation slices.

### 2. Never renumber a section in `docs/design/`

Hundreds of `§N` cross-references point into those documents from Zig source
comments, from corpus fixture intent comments, and from each other. Move text
between sections if you must; leave the numbering alone.

### 3. Tests are black-box, and they are the asset

The binary is a closed box driven by source files on disk and flags; its outputs
are emitted JavaScript, diagnostics and exit codes. **Every defect gets a fixture
under `tests/corpus/` that fails before the fix and passes after** — prove it by
stashing the fix. Prefer `tests/corpus/run/`, which executes the emitted
JavaScript, whenever behaviour is visible at runtime. In-source Zig tests are a
supplement and never the coverage.

A fully green `zorg build test` has repeatedly coexisted with real defects that
only a corpus fixture or a read-only review caught. Treat a green suite as the
floor, not the evidence.

### 4. Three gates, and they pass on `master`

```sh
zorg build gates    # test, test-blackbox, fmt-check and beni-fmt-check in one build graph
```

All three pass on `master`, so a failure is yours. Never commit red or
unformatted code, and never commit a slice that is half-landed. The gate is
`zorg build gates` exactly, with no filter; a filtered run is not the gate.
Add `-Dllvm` when *Building* says to.

### 5. Determinism is a requirement, not an aspiration

Ids are input-derived and assigned **before** any parallel work starts — module
index comes from package, platform layer and the path below the package root
(`fast-compiler.md` §10, amended 2026-10-02), never completion order and never
where the project lives on disk. The determinism test runs
the corpus at `--jobs=1` and `--jobs=8`, twice each, and byte-compares every
stream and output file. Anything that makes output depend on thread timing is a
bug, not a trade-off ([`fast-compiler.md`](docs/design/fast-compiler.md) §10).

### 6. `foreign` is privileged, and `core/` is embedded

Only platform packages may write `foreign`, and `core/` is compiled into the
binary. A `foreign` value binds to a sibling `.js` file by name, one export per
declaration, and four build-time checks enforce the shape
([`boundary.md`](docs/design/boundary.md) §4): the two-shape type rule, exact
export coverage, import coverage, and the export's arity. Do not widen that
surface to make something convenient — and note that §4's list of accepted
export FORMS is part of the contract, so a sibling writes its parameter list at
the export.

### 7. Guarantees, not restrictions

The owner's stance, 2026-09-19: **"Beni's job is to make the error guarantees —
like Elm does — but not to enforce anything on the devs. If devs need to reach
for `Int32` then let them."** `Int32` was an *example* of it, not the point.

Test every rule against the guarantee it buys. A rule that protects one — no
runtime exception, no silent wrong answer, exhaustive matches, managed effects —
stays, and is an error: irrefutable patterns in parameters, cyclic values, the
`foreign` wall and its arity check are all of this kind. A rule that only
encodes taste, or "you should not need that", does not belong: make it a
warning, give it an escape hatch, or drop it. The cap of 64 inferred constraints
is the model of a limit done right — it bounds a real blow-up and an annotation
lifts it.

A capability gap is filled **inside the wall**, not answered with "work around
it". Rule 6 means an ordinary developer cannot write `foreign`, so whatever
`core/` and the platforms do not ship, the language is withholding — wrapping
32-bit multiply was Elm's example of exactly that
([`fast-compiler.md`](docs/design/fast-compiler.md) §3.1). When recommending a
refusal where no guarantee is at stake, say so and offer the warning.

### 8. The UI is as fast as Solid, and JSX is part of the language

The owner, 2026-09-20: **"I want built in JSX in the language. … I want a Beni UI
to be fast, as fast as solid, the runtime cannot be a limitation."**

**SolidJS 2 is the performance gold standard for UI**, as Effect v4 is for
effects. No UI design is recommended on an assumption about speed: it is
measured against Solid 2 with report 29's harness (js-framework-benchmark in
headless Chrome, plus the static-heavy page the table benchmark cannot see), and
a design whose runtime is structurally slower is not proposed. Quote orderings
and per-operation medians; a geometric mean of ratios over sub-millisecond
operations did not reproduce and is never a parity claim.

What the evidence says today
([`research/27`](docs/design/research/27-solid-2-as-built.md),
[`28`](docs/design/research/28-jsx-in-beni.md),
[`29`](docs/design/research/29-rendering-strategies-measured.md)): most of
Solid's speed is its **compiler**, not its signals, and that half is open to The
Elm Architecture — `view` compiled to cloned templates with a reference check
per dynamic hole beats Solid 2 on script on every benchmark operation, while a
**virtual DOM is the slowest sensible design measured** and is a fallback at
most, never the architecture. **Field identity is not load-bearing**: a value the
ownership checker proves unshared is written in place (the owner, 2026-11-15,
"like regular js does"; `backend.md` §4) — lists, `Dict`s and `Set`s on every chain that
enforces, records on `browser-inline` (the rest is #3114) — so a changed value can be the
*same object*. A hole refreshes because the compile-time write set names a
field it reads (`write-sets.md`), never because `===` says it changed; where the
write set cannot say, every hole below the path refreshes. No renderer may skip
work on an identity check of a value a program can write. Signals stay possible
as a library and are not forbidden (rule 7); they buy no speed.

**JSX is a language feature** — grammar, typing, formatter, codegen — specified
before it is built (rule 1), with the element and attribute vocabulary declared
by a platform package, never known to the compiler (rule 6). The plain-call
form stays and produces the same type. The open decisions are the owner's, in
[`plans/browser-decisions.md`](plans/browser-decisions.md); the plan is
[`plans/browser-platform.md`](plans/browser-platform.md).

### 9. No runtime errors — by wrapping every host API precisely, never by catching broadly

The owner, 2026-10-02: beni promises **no runtime errors**, and **how** it keeps
that promise matters as much as the promise. `core/` and the platforms wrap every
browser and Node API they expose, capture each failure the API documents
**individually**, and return it as a properly typed beni error (a `Result` whose
error type names that failure: `BadUrl`, `QuotaExceeded`, `NotFound`, …).

- **No broad `try`/`catch` is allowed.** Never `catch (e)` and map everything to one
  error, never `.catch(() => …)` or a promise rejection handler that swallows every
  reason, never a catch that "keeps going". A `catch` names what it expects —
  `e instanceof TypeError`, `e.name === "QuotaExceededError"`, a `DOMException`
  code — and **re-throws everything else**.
- **An unknown error crashes.** A failure the wrapper did not anticipate is a bug in
  beni or in the host, not a value: it must stop the program (the decided defect
  rule: a crash screen in development, logged and stopped in release), never be
  disguised as a typed error or silently dropped.
- `Js.finally` (cleanup that always runs and does not catch) is not a `catch` and
  stays allowed. A review that finds a broad catch treats it as a defect.

### 10. Never bend the design to make a check pass — stop and report

The owner, 2026-10-02, after an agent rewrote `core/Schema`'s engine in JavaScript
because the beni version made tests expensive: **a failing test, a
gate or a slow compile is a finding, never a reason to change the design.**
When the intended design (core written in beni, a decided syntax, a decided
representation) hits a wall, **stop, keep the intended design, and report the wall as the
defect to fix** — here, "the compiler checks all of `core/` in every process". Never
switch language, representation or approach, weaken a test, disable its hang guard,
or move code behind `foreign` to get green, unless the owner agrees first. A manager who merges such
a workaround is equally at fault.

## Operational

### Work is tracked in GitHub issues

The owner, 2026-10-15: **every piece of work has a GitHub issue** (`canassa/beni`) —
a slice, a defect, a research question, a follow-up a review leaves behind. The
issue list is the one place to see what is open, who is on it and what is
waiting.

- **Before starting**, find the issue or open one (`gh issue create`): what is
  wrong or wanted, the evidence (file:line, measurements, the report it comes
  from) and what "done" means. A defect found mid-task gets its own issue
  instead of a note that scrolls away.
- **While working**, label it `in progress` and say who (a person, or which
  agent) in a comment; remove the label if the work stops unfinished.
- **The PR names its issue** — `Closes #N` when it finishes it, `Part of #N`
  when it doesn't — so merging closes it.
- **Debt a PR leaves on purpose** (a review finding declined for later, a
  measurement owed, a pending fixture) gets an issue, linked from the PR.
- An issue for a decision that is the owner's says so in its title or first
  line.

### Work lands through pull requests

The owner, 2026-10-08: **all work is carried through pull requests on GitHub**
(`canassa/beni`); nothing is pushed to `master` directly.

1. Branch from an up-to-date `origin/master`, one slice per branch, named for
   what it does. Run `zorg build gates` green before opening the PR (rule 4).
2. Open the PR with `gh pr create`. The body names its issue (`Closes #N` or
   `Part of #N`), says what changes and why, the
   measurements a claim rests on, any known debt accepted on purpose, and
   anything the reviewer should look at twice.
3. **The Claude Code Review workflow** (`.github/workflows/claude-code-review.yml`)
   reviews every PR when it is opened and on every push, and posts inline
   comments. To ask it something or request another pass, comment on the PR with
   `@claude …` (`.github/workflows/claude.yml`).
4. **The review is advice, not law.** Answer every finding: fix it in a new
   commit, or reply on the PR saying why you disagree. This document and the
   design documents outrank the reviewer — a suggestion that would break a rule
   here (disable a hang guard, add a broad `catch`, bend the design) is declined with
   the rule named.
5. Merge when the gates are green and every finding is fixed or answered:
   `gh pr merge --rebase --delete-branch`, so each slice keeps its own commits
   on `master`. Never force-push `master`.

### The skill for coding agents is kept current — `skills/beni/`

`skills/beni/` is the skill a developer's coding agent installs to write beni
(`frontend.md` §12; `beni skill install <dir>` copies it from
`<prefix>/share/beni/skills/beni/`). It is for a developer who **writes beni**,
not for one who works on the compiler (that is `.claude/skills/`). **A pull
request that adds or changes a feature a user sees — syntax, a core module's
public surface, a platform's API, a diagnostic, a command or a flag — updates
`skills/beni/` in the same pull request.** Rules:

- Every `beni` code block in the folder is a whole module that `beni check`
  accepts and `beni fmt --check` passes, or a `beni refused=<code>` block
  that fails with exactly that code; a fragment is tagged `text`. The gate
  `tests/blackbox/skill_test.zig` runs them against the binary of the commit.
- `references/api-*.md` are generated: run `zorg build skill-api` after a
  change to a public signature of `core/` or a platform, and commit the
  result. The gate fails while they are stale.
- `references/cli.md` names every command and flag of `beni help`; the
  gate fails when one is missing or one is gone.
- Write it in ASD-STE100, short, facts only; name no plan item, slice or
  issue. Each topic file ends with the design sections it comes from.

### Captain's log — `plans/diary/` (ADD AN ENTRY AFTER EVERY SESSION)

`plans/diary/` is an **append-only** captain's log of all work on this repo,
**one file per entry**. **At the end of any session where you did real work,
add an entry**: a new file `plans/diary/YYYY-MM-DD-HHMM-<slug>.md`, whose first
line is the heading `## YYYY-MM-DD HH:MM TZ — <short title>` (get the real
timestamp with `date`; the file name uses the same date and time), then
**What I did** and **What I learned**. `<slug>` is the title in lower-case
kebab case, at most 60 characters; if the name is taken, add `-2`. The names
sort in time order. Never edit or delete a prior entry (correct a past
statement in a *new* entry). **Do this proactively — do NOT wait to be asked.**
The log was one file, `plans/diary.md`, until 2026-10-15; every two branches
that logged a session conflicted in it, so it was split (issue #123,
[`plans/diary/README.md`](plans/diary/README.md)).

### Skills

`zig-developer` for any Zig syntax, stdlib or build-system question (beni's
compiler is Zorg, a Zig 0.17 fork) — Zig's API churns between releases, so do
not answer from memory. `write-tests` for the
testing discipline above. `commit` for the repo's commit format. `roc-zulip` for
primary-source evidence on how Roc's compiler works and why, and `hackernews`
for what practitioners reported about shipping a technology — the users talking
back, where `references/talks/` is one person's prepared argument.
`hand-minify` whenever JavaScript is to be made smaller by hand: size is measured
after brotli, one change at a time.

### References

`references/` holds large vendored submodules: the Zig compiler and std (the
gold standard for both idiomatic Zig and the data-oriented architecture beni
copies), `elm-core`, and **`references/effect`** — Effect-TS v4 (`main` at
`4.0.0-rc.116`, pinned 2026-09-19, shallow), the owner's **gold standard for the
effects work**: beni aims at Effect's level of quality and API coverage, while
not inheriting what Effect must do only because it lives in TypeScript
(generators, type-level encodings). **`references/solid`** (SolidJS 2, branch
`next`, `2.0.0-rc.9`, with its signals core in-tree) and
**`references/dom-expressions`** (the JSX compiler and DOM runtime Solid is built
on), pinned 2026-09-20, are the gold standard for UI performance (rule 8);
`references/elm-browser` and `references/elm-virtual-dom` are Elm's browser
runtime, read for report 24. **The release optimiser's prior art** (pinned 2026-10-02 for
[`research/52`](docs/design/research/52-release-optimiser-state-of-the-art.md)): `references/llvm-project`,
`closure-compiler`, `graal` and `ghc` (shallow and sparse: their optimisation passes only), `mlton` and
`egg`; `references/README.md` lists the pinned commits and the sparse-checkout commands. Commit the
submodule *pointer*, never vendored contents.

**`references/talks/`** is the one part of `references/` that holds plain files: talks
and streams kept as primary-source evidence, one directory each with `raw.txt`
(the paste, never edited), `transcript.md` (time-linked, lightly corrected) and
`notes.md` (the argument, a topic index, and what it means for beni's open
decisions). Auto-caption transcripts are unverified — quote from the video. A
talk is somebody's argument and is never normative. Its
[`README.md`](references/talks/README.md) is the index and the convention.
