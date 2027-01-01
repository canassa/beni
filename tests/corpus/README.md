# tests/corpus — the fixture tree

`tests/blackbox/corpus_test.zig` walks this tree at test time and generates
one black-box test case per fixture file, named by its path. **Adding a test
is dropping in a file.** Every case drives the real installed binary
(`./zig-out/bin/beni`) through files and flags only, and asserts on its
outputs: stdout, the JSON diagnostics on stderr, and the exit code.

## Directories

| Directory | The compiler runs | Compared against | Meaning |
|---|---|---|---|
| `parse/good/` | `dump --stage=ast` | `<name>.ast` | parses clean; the AST golden pins the tree |
| `parse/bad/` | `check --diagnostics=json` | `<name>.diag` | must fail; the **whole** diagnostic list is the golden |
| `parse/*/`, optionally | `dump --stage=tokens` | `<name>.tokens` | when the file exists: the lexer's token stream and comments, for decisions the AST cannot show (which `<` opens markup, where a text run ends); create it empty and bless to opt in |
| `fmt/` | `fmt --stdout` | `<name>.expected` | formatter output; `.expected` must be a fixed point and parse to the same AST as the input |
| `bir/` | `dump --stage=bir` | `<name>.bir` | lowering golden: resolution, desugaring, interface skeleton |
| `check/good/` | `check`, then `dump --stage=interface` | `<name>.iface` | resolves clean against the project and core; the golden is the module's public face |
| `writes/` | `check` on `browser-inline` (only the ownership checker's codes may refuse it), then `dump --stage=writes --platform=browser-inline` | `<name>.writes` | the write-set pass (`write-sets.md` §8.1): per message key its write set and class, per view hole its class and reads; a project may name its sources elsewhere (`_expected.sources`), carry the hidden `--writes-work` cap (`.writes-work`), and be the gate of §8.2 (`.gate`: its `keys` lines must show two thirds bounded) |
| `ownership/` | `check`, then `dump --stage=ownership` | `<name>.ownership` | the ownership checker's report ([`ownership-kernel.md`](../../docs/design/ownership-kernel.md)): each list, dictionary and record write it judges, with its verdict (`accepted` or `rejected`) and the reason, a summary of each top-level value and the totals of each module; a project takes `_expected.ownership`. Beside a `.platform` file, one platform per line, the fixture is a case per platform (`<name> [<platform>]`), checked and dumped under it, with one golden per platform (`<name>.<platform>.ownership`, the last part of a path); a fixture with no `.platform` file is checked and dumped with no platform. Where the chain enforces (every chain but one on `browser`'s `dom` lowering, and no platform; `backend.md` §4, amended 2026-12-23), the `check` must fail, with the ownership codes alone, at the position of each, exactly when the report has a rejected line that stops it, a false word or a `limit` line, and elsewhere it must pass (§28.10, §16.7). A rejected line of a record (its operation `update`, or its place a field slot, `…f=`) stops it only on a chain whose lowering writes records in place (`browser-inline`). With a `.cached` file (its reason), each such `check` is run twice more with a cache directory of its own — writing every cache entry and summary block, then installing them — and both must agree with the `--no-cache` one (§28.4). |
| `typekeys/` | `check`, then `dump --stage=typekeys` | `<name>.typekeys` | the checker's type-key artifact (`checker-v2.md` §36): every node, the keys the module adds to the wild set, each local's key and each allocating instruction's; a project takes `_expected.typekeys`; the fixture must check clean, and a `core/` fixture is checked with `--core` |
| `repkeys/` | `build --release --rep-keys` (hidden) | `<name>.repkeys` | the representation keys a release build lowers with (`js/RepKeys.zig`, `backend.md` §9): the build's table of canonical closed types, each with what it is at run time and whether it is in the wild set, then per module every name and node lowering keyed; a project takes `_expected.repkeys` and may carry a `platform/` of its own; `repkeys/inline/` builds for `browser-inline`; the build must say nothing |
| `check/bad/` | `check --diagnostics=json` | `<name>.diag` | must fail resolution; the **whole** diagnostic list is the golden |
| `build/bad/<Dir>/` | `build --diagnostics=json --platform=…` | `<Dir>/_expected.diag` | must fail the BUILD: exit 1, the whole diagnostic list, and no `out/` |
| `build/bad-release/<Dir>/` | the same, **plus `--release`** | `<Dir>/_expected.diag` | must build clean WITHOUT the flag and fail with it (`backend.md` §9's refusal of `Debug`) |
| `external-platform/` | explicit scenarios in `external_platform_test.zig`, against the compiler carrying the toy Zig lowerings | expectations in the scenario | generated markup expressions; source projects copied into a test world |
| `run/` | `build --platform=node`, then `node out/_main.mjs` | `<name>.expected` | **the second boundary**: the emitted program's stdout |
| `run/`, with `<name>.requests` | `build --platform=node`, then `node tests/serve/driver.mjs out/_main.mjs <name>.requests` | `<name>.expected` | a server program driven by the script: the transcript of its answers, then its streams and exit (*A server program*) |
| `browser/` | `build --platform=tests/platforms/page`, then the program in a page, driven by `<name>.steps` | `<name>.expected` | the second boundary in a DOM: the page after the load and after each step |
| `browser/gpu/<Dir>/` | `build --platform=tests/platforms/gpu` (`gpu-test`, over `browser-inline` since A10 of `plans/966-port.md`), then the page as above | `_expected.expected`, a defect's `_expected.release-expected` | WebGPU (`docs/design/webgpu.md` §10): the gates run each page on the platform's fake host, whose `GpuHost.inject` injects the faults the ledger names; `zorg build test-webgpu` runs the same pages in Chrome on a real adapter (SwiftShader), with `_expected.webgpu-expected` where Chrome's page differs and `_expected.webgpu-skip` (its reason) for a page it cannot run, and counts `passed`, `unsupported` and `skipped` apart |
| `browser/prerender/<Dir>/` | `build --platform=browser-inline`, with and without the hidden `--no-prerender`, each in both modes, then each page opened on the file it wrote that a host answers the script's address with | `_expected/<page>.html`, `_expected.expected` | a prerendered page (`prerender.md`): the page the build writes, and one transcript for the page with no view and the prerendered one (*Prerendered pages*) |
| `browser/reference/` | `build --platform=browser-reference` by the compiler that carries `tests/platforms/reference` (`BENI_REFERENCE_EXE`, the toy compiler), then the page as above | `<name>.expected` | the test-only oracle for `browser-inline` (`docs/design/browser-reference.md`): its own pages, each golden read against the normative section its header names, never against `browser-inline`; never shipped, so no other compiler builds them |
| `workers/` | `build --platform=cloudflare`, then `node tests/workers/driver.mjs out _expected.steps` under Miniflare | `_expected.expected` | a Worker (`boundary.md` §9.12 (k)): the transcript of each request's answer and the Worker's console; a fixture's `host-faults.mjs` makes a host call fail (*A host fault*); projects only, two cases each (the development build, and `--release --allow-debug`, each with a digest of its own); not a gate — `zorg build test-workers` in `nix develop .#workers` (*A Worker*) |
| `regress/` | as above, by subdirectory | as above | named after the bug they pin, e.g. `Shadowing2.beni` |

**Warnings on a fixture that compiles.** A `check/good/`, `writes/`,
`emit/`, `run/` or `browser/` fixture must compile silently, unless it
carries a `.diag` golden (`_expected.diag` in a project): then the warnings
its compile prints are compared with it byte for byte, and a `.diag` on a
fixture that compiles silently is refused. It exists for a program that
means what a warning is about — a fixture that prepends in a loop on
purpose meets `prepend_in_loop` (`checker-v2.md` §35) — so the warning is
pinned rather than hidden.

The two `check/` kinds also take a **directory** as one fixture: every
`.beni` under it is a module of one project, and the golden is
`<name>/_expected.iface` or `<name>/_expected.diag`. Cross-module
resolution needs more than one module to exist, so that is where imports,
cycles and interfaces are actually tested (`docs/design/checker.md` §3).

`build/bad/` is **only** the directory form, and there the whole directory
is the project: every file under it is copied, not only the `.beni`s,
because the fixture may carry its own **platform package** — the thing
`boundary.md` §4's sibling checks are checks of. A `platform/`
subdirectory means `--platform=platform`, and without one the build takes
`--platform=node`; there is no per-fixture flag file. Under
`build/bad/workers/` the build takes `--platform=cloudflare`: that
platform's own refusals, such as an object's `tick` that may wait
(`boundary.md` §9.12 (e.5)), which the `workers/` kind cannot hold. That kind exists
because nine diagnostic codes could be produced nowhere else: six need a
platform, and three (`missing_main`, `main_not_program`, `duplicate_main`)
need a build, `check --platform` having deliberately no opinion about
`main`. See `build/bad/README.md`, and `plans/coverage-audit.md` Part A for
the three that are still blackbox-only.

A `run/` project may carry a `platform/` directory the same way, and is
then built with `--platform=platform` in a world of its own: a test platform
layered on `node` is how a program observes what only a platform may write,
such as `run/MarkupFieldIdentity`'s `refEq` (`backend.md` §15.8).

`build/bad-release/` is that kind again with `--release` added and
`--allow-debug` left off: a fixture there must build **clean** without the
flag and fail with it, which is the only way to state `debug_in_release` —
the one code in the catalogue a development build cannot produce
(`backend.md` §9's *`Debug` is refused, not pinned*). Its own
`README.md` has the four assertions.

`run/` builds every fixture twice, in development and with `--release
--allow-debug`, and runs each build under Node — unless the run-hash cache
holds the build's digest, which says that exact build was verified before.
The digest covers every file of the output tree (its path and bytes;
`_manifest.txt` left out, since it only lists the others' hashes), the
golden the build is compared with (`.expected`, or `.release-expected` for
the release build when there is one), the build's name and the Node
version. Any change to one of them makes the build run under Node again,
exactly as it would with no cache, and the gates say in one line how many
did. A build that ran, exited as expected and matched its golden writes its
digest into the cache: one empty file, `<dir>/<sha-256>`, written
atomically (a named temporary file in the directory, then a rename), so two
processes that verify the same program both succeed; a writer killed in
between leaves a 16-digit temporary file, which is never read as a digest.
The digest written is of the bytes the compare used, not of a golden read
before the run. A build that fails writes nothing. A blessing run
(`BENI_WRITE_EXPECTED=1`) writes no digest for the build it blesses — a
golden written from the output is no verdict — while the fixture's other
passes, compared with the golden it just wrote as always, are verified and
recorded. A cache that cannot be read or written prints one warning, and
every build runs and nothing is recorded. A record file that comes back
into the corpus — `<fixture>.run-hash`, `.release-run-hash`,
`.fuzz-run-hash`, or `tests/blackbox/run-hashes.txt` — fails the walk,
every one named, with the fix: delete it (`git ls-files '*run-hash'
tests/blackbox/run-hashes.txt` lists them), and for a `browser/tea` page's
value fuzz add the `.value-fuzz` marker. The cache is the
directory `BENI_RUN_HASH_DIR` names — the dev shells set
`~/.cache/beni-run-hashes`, one directory for every worktree, which is safe
because the digest covers every input of the verdict; empty means no cache.
Nothing is committed, and nothing records on demand (the owner,
2026-10-23, #875): a fresh clone, a new Node or a change to what the
compiler emits runs the affected programs once. On CI `actions/cache` keeps
the directory, saved from master and restored into every run; a pull
request writes only in its own scope, under a key that also hashes the
harness (`tests/blackbox/`, `tests/browser/`, `tests/serve/`,
`tests/workers/`, `tests/test_runner.zig`, `build.zig`; the owner,
2026-10-28), so a pull request that changes what "passed" means restores
nothing it recorded with the old meaning. Locally one directory serves
every worktree, so run a branch that changes the harness with a
`BENI_RUN_HASH_DIR` of its own. Headless Chrome (`zorg build test-browser`)
looks nothing up and records nothing: it runs every page, every time (the
owner, 2026-10-28), and no page fuzz (the owner, 2026-11-09, #2340).
The code is
`tests/blackbox/run_hash.zig`, and `run_hash_test.zig` drives the walker to
show a verified build skipped, a changed one run, a mismatch failed with
nothing written, and one digest written by eight writers at once.
A program a black-box scenario runs goes through the same cache; its digest
covers the same things: the emitted output tree, the expectation written in
the test and the Node version. A script that lives in the project directory
rather than in that tree contributes its own bytes, and the rest of the
project, `.beni-cache` included, contributes nothing.

### A program that must crash

A `run/` fixture with a `<name>.crash` golden (`_expected.crash` in a
project) asserts a defect (`boundary.md` §4.1, `CLAUDE.md` rule 9): the
program must exit **1**, its standard output must still be `.expected`
(what it printed before the defect), and its standard error must contain
the `.crash` file's text, its final newline left out — one line of Node's
report, such as `Error: disk on fire`, since the rest of the report is
stack frames whose paths are the test's own. Without a `.crash` file a
`run/` program must exit 0, as before. The `.crash` text is part of what a
build's run hash covers. `.crash` is never blessed: write it by hand.

### A server program

A `run/` fixture with a `<name>.requests` script (`_expected.requests` in a
project) is a server (`boundary.md` §9.10 (h)). Each of its two builds is
run by `node tests/serve/driver.mjs out/_main.mjs <name>.requests` in the
project directory, instead of by `node out/_main.mjs`, and the driver's
transcript is the golden. The driver starts the build as a child with
`tests/serve/preload.mjs` imported first, which writes the address of each
server the program binds to a pipe (file descriptor 3). So a fixture
listens on port 0, the driver learns the port from the pipe, and **the port
never appears in the transcript**. The script is one JSON object per line,
`#` for a comment:

    {"method": "GET", "path": "/items?limit=3", "headers": {"accept": "text/plain"}, "body": "…"}
                                a request to the program, printed as `> GET
                                /items?limit=3`, its headers as `> name:
                                value` (a value that is a list is one header
                                line per entry), then a blank `>` line and the body,
                                one `> ` line each, when there is one; the
                                answer is `< 200`, each response header as
                                `< name: value` in the order received with
                                `date` left out, then a blank `<` line and
                                the body lines; a request the client cannot
                                complete prints `< (error ECONNRESET)`, with
                                Node's code; one unanswered for 5 s prints
                                `< (no response in 5000 ms)`
    {…, "detach": true}         the same request, not waited for: its answer,
                                or `(error …)` when its connection ends, is
                                printed after the last step under
                                `--- detached ---`, in completion order
    {…, "abort": true}          the same request with `expect: 100-continue`,
                                given up on when the server answers `100
                                Continue`: the server has the request, and
                                the client left before it answered
    {"raw": "GARBAGE\r\n\r\n"}  those bytes on a new connection; prints
                                the first line of the answer and `(closed by
                                the server)`
    {"cut": {"path": "/x", "declared": 10, "body": "abc"}}
                                a request whose body stops short: the headers
                                with that `content-length`, the body given,
                                then the connection closes
    {"signal": "SIGTERM"}       the signal, to the program

A script also drives WebSocket clients (`boundary.md` §9.11 (l)), each with a
name, through the driver's own small RFC 6455 client, which prints the
handshake and can send the frames no conforming client sends. What the server
sends a socket is kept, in order, until a `receive` step takes it, and a close
frame the server sends first is answered at once with the same code, as a
browser answers one:

    {"socket": "a", "path": "/arena", "protocols": ["v1"]}
                                open socket `a`: `> (socket a) GET /arena
                                ["v1"]`, then the answer as a response is
                                printed, each line `< (socket a) …`, a 101's
                                `sec-websocket-accept` checked and shown as
                                `(the right key)`. Optional: `"method"`,
                                `"http": "1.0"`, `"host": false` (no `host`
                                header), `"upgrade"` (the header's value),
                                `"version"`, `"key"`, `"headers"`, and
                                `"wait": false`, which does not wait for the
                                answer: an `answer` step prints it later
    {"answer": "a"}             wait for, and print, the answer of a socket
                                opened with `"wait": false`
    {"send": "a", "text": "hi"} a text message: `> (socket a) "hi"`
    {"send": "a", "repeat": 300, "bytes": 1024}
                                300 messages of 1024 bytes, `<i> ` then `x`s,
                                in one write
    {"send": "a", "repeat": 24000, "opcode": 10}
                                24000 empty frames of that opcode, masked, in
                                one write: 6 bytes each, for a chunk of many
                                frames
    {"send": "a", "frame": {"opcode": 1, "text": "x", "fin": false, "mask": false, "rsv": 4, "hex": "…", "length": 9}}
                                one frame as written, for a fault: the
                                payload is `text` or `hex`, `length` the
                                length the header declares
    {"ping": "a", "text": "p"}  a ping; its pong is a message, `pong "p"`
    {"close": "a", "code": 1000, "reason": "bye"}
                                a close frame (no code when `code` is left out)
    {"receive": "a"}            the next thing socket `a` got: `< (socket a)
                                "text"`, `close 1000 "reason"`, `close (no
                                code)`, `pong "…"`, `binary <n> bytes` or `(the
                                connection ended)`; `(nothing arrived)` after
                                5 s
    {"receive": "a", "count": 128}
                                the next 128 text messages, summed up as
                                `128 messages, <bytes> bytes`
    {"receive": "a", "until": "drained"}
                                every message up to the first that is the
                                text, which is printed after `… `
    {"pause": "a"}, {"resume": "a"}
                                stop and start reading the socket
    {"drop": "a"}, {"reset": "a"}
                                end the TCP connection, with a FIN or with a
                                reset, and no close frame
    {"page": "<entry.mjs>", "steps": "<file.steps>"}
                                run a page program under the page driver
                                (happy-dom), opened from this server with
                                `--server`, and print its transcript, each
                                line `| …`; with `"wait": false` it runs
                                beside the next steps, and with
                                `"wait-handshakes": true` the page driver
                                has `--wait-handshakes`
    {"page-wait": "<step>"}     wait, 5 s at most, until the page has run
                                that line of its script; the wait uses the
                                lines up to it, so a second wait for the
                                same line waits for the next one, and a
                                page that ended stops the wait at once
    {"page-end": true}          wait for the page to end, 20 s at most,
                                then stop it; print its transcript

A `{"fault": "socket:EIO"}` step, first in a script, makes the first socket
the program upgrades fail, as Node fails one (`error`, then `close`), with
that code after the client's first bytes: how a fixture reaches a network
failure, named or not. `socket:errno=ENETRESET` gives the error only that
number, with the `code` Node gives a number libuv does not name, as on
macOS and the BSDs.

After the last step the driver waits up to 5 s for the program to exit, then
prints `--- stdout ---`, `--- stderr ---` and `--- exit <code> ---` (or
`--- exit signal <name> ---`, or, after a SIGKILL, `--- exit killed: still
running after the last step ---`). Standard error goes through one filter,
so a crash is deterministic: the project directory's absolute path becomes
`<project>`, lines that start with `    at ` are dropped, and the
`Node.js v…` line is dropped. An IPv4 address before a `:port` becomes
`<address>`, and so does any quoted value of an indented `address:` line of
an error's properties; an IPv4 address anywhere else stays as it is. The
bound port after an IPv4 address, or on an indented `port:` line, becomes
`<port>`; any other port stays as it is, so a line that names the wrong
port differs. A `logfmt` line with `timestamp` first, the one `Io.run`'s
sink writes, has its time as `timestamp=<time>`. The driver connects to
`127.0.0.1` only, so a served fixture listens on `127.0.0.1`: an IPv6
address stays in the transcript, except as the value of an `address:` line.
The driver exits 0 whatever the program did; what it did is the
transcript. A served fixture has no `.crash`: the crash is in the
transcript.

The digest of a served build covers what a `run/` one covers, and the
driver's bytes, the preload's and the script, so a change to any of them
runs the program again (`tests/blackbox/serve.zig`).

### A program whose schemas are all compiled

Every `run/` fixture checks its development output for the removed Schema
interpreter: if `_core/Schema.mjs` exists, it must declare neither `Schema$run`
nor `Schema$box`. A `<name>.compiled-schemas` marker additionally requires that
module to exist; browser fixtures use the marker to opt into the same assertion.
The marker is written by hand and never blessed. The check reads the output of
the existing development build and adds no build pass.

### The ownership differentials: records and lists in place

A `run/` fixture with a `<name>.in-place` file (`_expected.in-place` in a
project) is built three more times with its records written in place
(`--records-in-place`): under the record stale-read sanitiser
(`--sanitize-records`), as shipped, and under `--release` against
`.release-expected` when it has one. Each must print `.expected`, which was
recorded under spreads (`ownership-checker.md` §31.12).

A `run/` fixture with a `<name>.sanitize-lists` file (its reason) is built
once more with list and record demands enforced (`--records-in-place`) and
under the list stale-read sanitiser (`--sanitize-lists`, `ownership-v2.md`
§7.3): every list write the checker accepted (its lowering channel,
`src/own/Hoists.zig`) runs on a copy and poisons the list it wrote, so a
holder older than the write traps where it reads it, a read of its length
included, whatever reaches the reader. It must print
`.expected`, or, with a `<name>.sanitize-lists-crash` file, crash as
`.crash` says a program must, with that file's text: a crash only this pass
makes. Then each module it wrote is checked against its `dump
--stage=ownership`: the sites the build wraps must be
exactly the list and dictionary writes the dump accepts, by position and
writer. Such a fixture with no `-crash` file is also built as a release with its
records written in place too (`--records-in-place --release`), in the release
part, and must print the release golden: the specialiser and the optimiser
over the in-place lowering (research report 152). Every build writes its
accepted list writes in place, so the plain builds print the in-place answer,
and the sanitised pass is their reference (`backend.md` §4, amended 2026-12-23).

A `browser/` page may carry a `.sanitize-lists` file too, on any
platform: the page is built once more under `--records-in-place
--sanitize-lists` and must show `.expected`, and the program's own modules
must call the sanitiser. These are the tests of `boundary.md` §9.4.8, one per platform
that renders markup (`run/SsrHolesInPlace`, `browser/dom/HolesInPlace`,
`browser/tea/HolesInPlace`, `browser/inline/HolesInPlace`): a runtime that
kept a list from a hole and reads it after `update` wrote it traps.

A fixture or a page with a `<name>.sanitize-lists-refuses` file is a fixed
soundness defect: the checker must refuse it under `--records-in-place`,
which enforces list and record demands on any chain, with exactly the
refusals the file names (below). Where its plain build refuses some of them —
every one on `browser-inline`, every one but a record's (`record_still_used`)
on any other chain that enforces (`backend.md` §4, amended 2026-12-23) — the
plain build must exit 1 with exactly those, and the fixture has no program to
run: no run, no release pass, and no `.expected`, which the harness refuses
to see kept. Otherwise it runs as every fixture does, and when the checker
accepts it under `--records-in-place`, a `run/` fixture's sanitised build
is run anyway and the case fails, its trap or its other output the evidence;
a page fails at once (`browser/dom/KeptLetInPlace`). Such a file alone puts
a fixture in the pass, so the gates read every one and a fixture that stops
being refused fails.

The `-refuses` file names the refusal it expects. A line that starts with `#`
is the reason. Every other line is one refusal, `line:col code writer`: the
position of its diagnostic, the ownership code, and the first word of its
message out of its backticks: the writer (`List.push`, or the function that
writes) where the message names one, else the word that starts it (`This`,
`The`). The build's refusals, in the order it prints them, must equal those
lines exactly, so a refusal of another write, or of one more write, fails the
case even when the named write is accepted. A line whose last word is
`records-in-place` (`39:19 stored_still_used Ref.modify records-in-place`) is
a record stored in a cell: the build under `--records-in-place` refuses it, the
word left out, and the plain build on a chain that enforces lists only does
not, as with a `record_still_used` line.

The same file also pins a safe program that the checker refuses for want of
precision, until the issue its reason names is fixed (`browser/inline/MarkupValues`):
its reason says it is safe
and names the issue, and the case fails, as for a soundness pin, the day the
checker stops refusing it, so the pull request that wins the precision back
removes the file and gives the page its golden.

These files hold their reason, are written by hand and never blessed, and their
passes' digests go to the run-hash cache as every pass's do. `BENI_IN_PLACE=all` (`zorg build
test-records-in-place`) gives every `run/` fixture and every
`browser/inline/` page the record passes, and `BENI_IN_PLACE=lists` (`zig
build test-sanitize-lists`) the list pass; there a program the ownership
checker refuses under the pass's flags is skipped, and nothing is recorded.

### A Worker

A `workers/` fixture is a project built for the `cloudflare` platform
(`boundary.md` §9.12): its modules, a `beni.json` whose `"exports"` lists the
Durable Object classes, a `wrangler.jsonc` as the author writes it (§9.12 (i);
the driver maps `compatibility_date`, `compatibility_flags`, `vars` and
`durable_objects` with `migrations` to Miniflare's options), and an
`_expected.steps` script. Each of its two cases — the development build, and
the release build — is run by `node tests/workers/driver.mjs
--miniflare=<index.js> out _expected.steps` in the project directory, under
Miniflare (the `workerd` nixpkgs' `wrangler` carries; `nix develop .#workers`
sets `BENI_MINIFLARE`), with `cf: false`, on 127.0.0.1, disposed at the end.
Nothing is deployed and no account is used. The transcript is the golden,
`_expected.expected`; the port never appears in it. Each of the two cases
has a digest of its own in the run-hash cache, covering the driver, the
script and the Wrangler configuration as well: `zorg build test-workers`
skips a build whose digest is there and records a build that matched. The
script is one JSON object per line, `#` for a comment:

    {"method": "GET", "path": "/items?limit=3", "headers": {"accept": "text/plain"}, "body": "…"}
                                a request, printed as `> GET /items?limit=3`,
                                its headers as `> name: value`, a blank `>`
                                line and the body when there is one; the
                                answer `< 200`, each header `< name: value`
                                sorted by name as the host keeps them, a
                                blank `<` line and the body lines; one
                                unanswered for 5 s prints `< (no response in
                                5000 ms)`
    {…, "detach": "long"}       the same request, not waited for, named
    {"answer": "long"}          wait for, and print, a detached request's
                                answer, each line `(long) < …`; one still
                                pending after the last step is printed then,
                                under `> (answer long, at the end)`
    {…, "abort": 20}            sent, then given up on after 20 ms; under
                                Miniflare the Worker's client is Miniflare's
                                own entry worker, so `request.signal` never
                                fires here (§9.12 (k), #600)
    {"socket": "a", "path": "/arena/x", "protocols": ["v1"]}
                                open a WebSocket client named `a` with the
                                `ws` library Miniflare carries, on the
                                Worker's port: `> (socket a) GET
                                /arena/x ["v1"]`, then the 101 and its
                                headers as `(socket a) < …`, or the refusing
                                response the same way; what the server sends
                                is kept, in order, until a `receive` step
    {"send": "a", "text": "hi"} a text message: `> (socket a) "hi"`
    {"send": "a", "binary": 3}  a binary frame of 3 bytes
    {"close": "a", "code": 4000, "reason": "bye"}
                                a close frame (no code when `code` is left out)
    {"close": "a", "frame": "03e7"}
                                a hand-made close frame, its payload in hex
                                (the code's two bytes, then the reason's), for
                                what the client library refuses to send: a
                                code outside 1000-4999, a reason that is not
                                UTF-8; `> (socket a) close frame 03e7`. A
                                payload over 125 bytes, or one that is not an
                                even count of hex digits, is a script error:
                                the driver stops with exit 2 and names the step
    {"drop": "a"}               end the connection with no close frame
    {"idle": 16000}             no event for 16 s, past the 5 s step limit,
                                for what the host does on its own clock:
                                hibernate an idle object; `> (idle 16000
                                ms)`. A count that is negative or not an
                                integer, a script whose idle steps sum over
                                60 000 ms, or an idle step with another key
                                is a script error, before anything runs
    {…, "until": "closed p2"}   any step but `idle`: wait for a console line of the
                                Worker that holds the text before the step
                                ends, since a line an object writes from a
                                socket event has no order with the mark;
                                `(no line "…" in 5000 ms)` otherwise, one
                                line on standard error names it, and the
                                run fails
    {"receive": "a"}            the next thing socket `a` got: `< (socket a)
                                "text"`, `close 1000 "reason"`, `binary <n>
                                bytes` or `error …`; `(nothing arrived)`
                                after 5 s
    {"receive": "a", "count": 3}
                                the next 3 text messages, summed up as `3
                                messages, <bytes> bytes`

After each step the lines the Worker wrote to its console follow, `| out:
…` and `| err: …`: the driver asks the Worker's test hook `/__beni/mark/<n>`
after each step and waits for its line, so a step's lines never land under
the next; the host's stack lines (`    at …`) are left out, since they hold a
store path. A request forwarded to a Durable Object whose path ends in
`/__beni/tick` fires the object's timer (a `ticked` event; 204, or 409 when
no timer is armed), and one ending in `/__beni/alarm` runs its `alarm`
(204); under `--test-hooks` the object arms no host timer. The host alarm
that the object shares with the wake (`boundary.md` §9.12 (e.5)) is not set
either: `/__beni/host-alarm` is its firing (204), and `/__beni/alarms`
answers `host <none|program|wake>, program <none|set>`. Each of the two
cases starts Miniflare once.

A script whose first step is `{"hooks": false}`, written exactly so, is
built without `--test-hooks`, both cases, as a user builds it. A
`--test-hooks` build lowers afresh every unit that reads the flag, so only
a build without it takes the binary's emit rows as a user's development
build does (`backend.md` §9, *The join*; #2019). Such a Worker has no
hooks: the driver asks no mark, and prints the console's lines after the
last step, those of `out` and then those of `err`, because the two streams
have no order between them. Give each step that must cause a line an
`"until"` with the line's text: Miniflare destroys both pipes at the end, so
a line that no step waited for may be lost. The `{"hooks": false}` line
anywhere else, or spelled otherwise, is a script error. **Begin each new
script with it, unless the script drives a hook**: `/__beni/tick`,
`/__beni/alarm`, `/__beni/host-alarm`, `/__beni/alarms`, `/__beni/hold`,
`/__beni/holds` or `/__beni/schedulers` (#2357).

**A host fault.** The real host throws only the failures the platform
names. A fixture that must see another one — the test of a `catch`, which
must let every other thrown value stop the program (`CLAUDE.md` rule 9) —
holds a `host-faults.mjs` (`boundary.md` §9.12 (k), #1263). It is a wrapper
entry module. The build does not change: it is the one a user makes. After
the build, the harness copies the file into the output directory as
`_host-faults.mjs`, and the driver starts the Worker from it in place of
`_worker.mjs`. The copy is in the output tree, so the digest covers it. For
a hand run, copy the file yourself. The wrapper

- imports `./_worker.mjs` (`import * as built from "./_worker.mjs"`);
- replaces a host call, so that it throws what the fixture names for one
  argument and calls the host for every other: a method on the prototype of
  a host object (`Object.getPrototypeOf(state.storage.kv).put`, in the
  constructor of a class that extends the build's;
  `Object.getPrototypeOf(env.ROOMS).idFromString`, in a `fetch` around the
  build's), or a global (`globalThis.URL`);
- exports the build's default and every object class again, since the host
  reads them from the entry.

The script then has a step that takes the host's own path through the
replaced call, and a step that takes the fault. `workers/HostFaultPut`,
`HostFaultFull`, `HostFaultId` and `HostFaultUrl` are the models. Give each
new `catch` of the `cloudflare` platform such a fixture, and prove it: with
the test of the `catch` changed to `λ_ → True` the fixture must fail.

### `browser/`: a program in a page

A `browser/` fixture is built like a `run/` one, twice, for the `page`
test platform (`tests/platforms/page/`: a view written with `foreign`
calls, a model, messages rendered on one microtask flush) — or, as a
project, for its own `platform/`. Each build is then loaded into a page of
its own by `tests/browser/driver.mjs` — both pages in one Node process, one
after the other — which runs `<name>.steps` (`_expected.steps` in a
project) against it, one step per line, `#` for a comment:

    click <selector> [ctrl|shift|alt|meta]… [button:<n>]
                                a bubbling `click` with those modifiers held
                                and that `button` (default 0); one whose
                                default a handler prevented logs `(click's
                                default prevented)`; a click on a link that
                                nothing prevented is stopped by the driver,
                                after every listener of the page, and logs
                                `(the host follows the link to "<href>")`,
                                so neither DOM leaves the page
    click <selector> <n>        `n` clicks in one task, then `(the step's task ended)`
    click-wait <selector> <target> "<text>"
                                a click, then a wait in real time, 5 s at
                                most, until the `target` element's text is
                                `text` or the page throws: for a native
                                worker's work, which the page's settling
                                does not wait for. Under `throws` only the
                                throw ends the wait, since the text can
                                show a task before the throw comes
    flush <selector>…           a click, then the program runtime's `flush()`
                                in the same task, then `(flushed)`; with
                                several selectors, each in turn, in one task
    input <selector> "<text>"   set `.value`, then `input`
    set <selector> "<text>"     set `.value` and dispatch nothing: a write no
                                event reveals, which only code outside beni
                                can make (`backend.md` §15.3, *Controlled
                                inputs*)
    type <selector> "<text>"    per character, in a task of its own: append
                                it to the live `.value`, then `input`
    select <selector> <start> [<end>]
                                `setSelectionRange`: place the caret, or a
                                range, in a text control
    insert <selector> "<text>"  edit at the selection: the selected text
                                replaced by `text`, the caret after it,
                                then an `input` (`insertText`). Neither DOM
                                has a call for it (happy-dom has no
                                `execCommand`), so the driver does the edit
                                itself in both, and the two agree
    selection                   a setup step (before the program loads),
                                after which every text control in the
                                transcript carries `.selection=<start>-<end>`
    key <selector> <key> [<modifier>…] [code:<code>]
                                `keydown` and `keyup` with that `key`, each
                                modifier (`ctrl`, `shift`, `alt`, `meta`,
                                `repeat`) set, `code` given (default `""`);
                                one whose default a handler prevented logs
                                `(keydown's default prevented)` (or `keyup's`)
    dblclick <selector>         a bubbling `dblclick` (`detail` 2), with no
                                `click`s before it
    mouse <selector> <name>     a bubbling `MouseEvent` of that name
                                (`mouseover`, `mouseout`, `mousemove`, …),
                                button 0; or `contextmenu`, the mouse event
                                that a browser dispatched before
                                `contextmenu` became a `PointerEvent`
                                (Chrome 92, Firefox 129, Safari 18.2): it
                                has no `pointerId`, `pointerType` or
                                `isPrimary`
    drag <selector> <name>      a bubbling drag event of that name
                                (`dragstart`, `drag`, `dragenter`,
                                `dragover`, `dragleave`, `drop`,
                                `dragend`): a `MouseEvent` in both DOMs,
                                with no `dataTransfer`, cancelable but for
                                `dragleave` and `dragend`; one whose
                                default a handler prevented logs
                                `(drop's default prevented)` (or its name's)
    pointer <selector> <name> [<x> <y>] [id:<n>] [type:<t>] [button:<n>] [buttons:<n>] [secondary] [box:<selector>] [trusted]
                                one `PointerEvent` of that name
                                (`pointerdown`, `pointermove`, `pointerup`,
                                `pointercancel`, `pointerenter`,
                                `pointerleave`, `pointerover`,
                                `pointerout`, or `contextmenu`, which a
                                current browser dispatches as a
                                `PointerEvent`) at the point `x`, `y`
                                (default 0 0), CSS pixels from the top-left
                                corner of the `box:` element's border box
                                (default the element itself; a selector
                                with no spaces); `pointerId` `n` (default
                                1), `pointerType` `t` (`mouse`, the
                                default, `pen`, `touch`, or `none` for
                                `""`), primary unless `secondary` (a
                                `contextmenu` is never primary, as the
                                standard dispatches it, and takes no
                                `secondary`); its
                                `button` the `button:` number, -1 to 5, and
                                its `buttons` the `buttons:` number, 0 to
                                63 (default 0 for each: the step sends what
                                it names, not what a device would). It bubbles and
                                is cancelable as the standard fires it:
                                `pointerenter` and `pointerleave` do
                                neither, `pointercancel` does not cancel,
                                `contextmenu` does both.
                                One whose default a handler prevented logs
                                `(pointerdown's default prevented)` (or its
                                name's). happy-dom has no layout: there,
                                only an element that an allow list places
                                has a box away from 0 (*layout*, below).
                                Name the point in the box of the element
                                that has the handler, and both DOMs print
                                the same transcript. For the gates to see
                                a handler convert the point to its own box,
                                place that element as the list allows and
                                point at a child of it. With `trusted`, a
                                user's mouse move to the point: only
                                `pointermove`, with the mouse's defaults
                                (`id:1`, `type:mouse`, primary) and no
                                `button:` or `buttons:`. It is
                                trusted (below): a `pointermove`, then a
                                `mousemove`, and neither logs a prevented
                                default. In Chrome the mouse goes to the
                                point, and a step whose point is over an
                                element outside the selector's fails
    press <selector> [right]    a user's click: trusted (below), in two
                                tasks — `pointerdown` and `mousedown`,
                                whose default focuses the nearest focusable
                                element the press is in (or takes focus from
                                the one that has it), then, the page
                                settled, `pointerup`, `mouseup` and
                                `click`; a listener the driver added on the
                                window, after every listener of the page,
                                logs `(a later listener ran)`. In Chrome the
                                press is at the element's centre, and a step
                                whose element is covered there — by a crash
                                screen, say — fails: no user could press it.
                                With `right`, a user's right-click:
                                `pointerdown`, `mousedown` and
                                `contextmenu`, then, the page settled,
                                `pointerup`, `mouseup` and `auxclick`, with
                                no `click`. The later listener hears the
                                `contextmenu`: it logs `(contextmenu's
                                default prevented)` when a handler prevented
                                it, then its own line. The order is that of
                                Chrome on Linux: another system can send the
                                `contextmenu` when the button comes up
    focus <selector>            `.focus()`
    blur <selector>             `.blur()`
    advance <ms> [tasks]        move the page's virtual clock on by `ms`,
                                firing each timer that comes due, earliest
                                first, the page settling after each as a
                                step's page settles (*The page's clock is
                                virtual*), before the next fires; with
                                `tasks`, `(the timer's task ended)` is
                                logged as each timer's callback returns,
                                before any microtask it queued; a callback
                                that throws is reported to the window's
                                `error` listeners, as a host reports it
    frame <n> [<ms>] [tasks]    draw `n` virtual frames, each `ms` (default
                                16) after the one before: the clock moves on
                                as `advance` moves it, then the callbacks
                                `requestAnimationFrame` was asked for before
                                the frame began run in one task, in the
                                order asked, each handed the frame's time;
                                one asked for while they run is the next
                                frame's. Each frame logs `(frame at <t> ms:
                                <k> callbacks)` before they run, `k` those
                                asked for before it began (one an earlier
                                callback cancels is counted, and does not
                                run); with `tasks`, `(the frame's
                                task ended)` is logged as its callbacks
                                return, before any microtask they queued;
                                the page settles after each frame, as after
                                a timer, before the clock moves on
    frames                      log `(frames: <n>)`, the frame callbacks
                                asked for and neither run nor cancelled
    event <window|document|selector> <name> [<n>]
                                `n` (default 1) plain `Event`s of that
                                name on the window, the document or the
                                element, in one task
    detail <window|document|selector> <name> <json>
                                one `CustomEvent` of that name whose `detail`
                                is the JSON value, as a host page pushes data
                                to a program (`Push.onPush`'s `rr-push`)
    stop                        the entry file's `stop` (`boundary.md`
                                §9.4.5, amended 2026-10-17), the page's
                                unmount; logs `(stopped)`
    url "<url>"                 `history.replaceState` to the URL, relative to
                                the page's (`"?q=1#/active"`); nothing fires
    hash "<#fragment>"          the same, then one `popstate` and one
                                `hashchange` on the window in the step's
                                task, as following a link to the fragment
                                does (happy-dom's own `location.hash` fires
                                two `hashchange`s and no `popstate`)
    back / forward              `history.back()` / `history.forward()`, then
                                wait for the `popstate` the traversal fires
    location                    log `(location: <path><?query><#fragment>)`,
                                the origin left out
    title                       log `(title: "<document.title>")`
    file                        as the script's first step: the page is
                                opened from a file, its address `file:`
    throws load                 after the steps that set the page up: the
                                program must throw while it loads
    element "<id>"              as a step before the program loads: a `<div>` of
                                that id in the body, for a program `mountAt`
                                places there
    store <local|session> "<key>" "<value>"
                                `setItem` on that storage
    storage <local|session>     log `(localStorage: {…})`, its items by key
    fullscreen <allow|refuse|unsupported|inactive>
                                how the page's scripted Fullscreen API
                                answers the next requests (default
                                `allow`): show the element, reject with a
                                `TypeError`, `fullscreenEnabled` false, or
                                no user activation
    fullscreen escape           leave full screen, as the user's Escape
                                key does
    timers                      log `(timers: <n>)`, the virtual clock's
                                timers that have neither fired nor been
                                cleared
    posted                      wait in real time, 5 s at most, until
                                every `iframe` of the page with a
                                `srcdoc` has loaded, and 100 ms more;
                                then log `(#<id> posted
                                <json>)` for each message a frame posted
                                to the page since the last `posted` (a
                                frame with no id is `iframe <n>`), by
                                frame in document order and, within one
                                frame, in the order it came; or `(no
                                frame posted)`. happy-dom runs no script
                                of a frame (*known differences*, below)
    listeners <window|document> [<name>]
                                log `(listeners: <n>)`, the listeners the
                                page added to that target (for that event)
                                and has not removed — what a program still
                                holds of the host, seen without its code
    respond <n> <status> "<body>" [<name>: "<value>"]…
                                answer the `n`-th request the page made
                                (1-based, in the order `fetch` was called)
                                with a `Response` of that status, body and
                                headers, its `url` the request's
    respond <n> <status> chunks "<a>" "<b>"… [<name>: "<value>"]… [open]
                                the same, its body a stream yielding each
                                chunk in a task of its own, the page
                                settling before each chunk and before the
                                end; with `open` the body never ends, as a
                                stalled server's;
                                answering a request the page aborted logs
                                `(fetch <n> was aborted: nothing hears the
                                answer)`
    fail <n>                    reject the `n`-th request with `new
                                TypeError("Failed to fetch")`, the Fetch
                                standard's network error
    socket <n> open ["<protocol>"]
                                the `n`-th WebSocket the page made opens,
                                with that subprotocol (default none); the
                                protocol must be one the page offered, and a
                                page that offered some must get one, since a
                                host fails any other handshake
    socket <n> message "<text>" the server sends a text message
    socket <n> binary <bytes>   the server sends a binary message of that
                                many bytes
    socket <n> close <code> "<reason>"
                                the server's close frame: `close`, clean
    socket <n> fail             the connection fails: `error`, then `close`
                                with 1006, not clean
    socket <n> error-only       the connection fails as WebKit fails one:
                                `error`, and no `close`
    socket <n> buffered <bytes> what the page sent and the host did not:
                                the socket's `bufferedAmount`
    socket blocked              the next `new WebSocket` throws a
                                `SecurityError`, as a browser's does for an
                                insecure socket from an `https:` page
    sockets                     log `(sockets: <n>)`, the sockets the page
                                made and has not closed
    socket <n> wait <k>|open|closed
                                with `--server` only: give the page what
                                the host's socket did, one event at a time
                                in order, until the socket has received
                                `k` messages in all, has opened, or has
                                closed; wait for the next event in real
                                time, 5 s at most
    throws <step>               any step above, which must make the page
                                throw: each uncaught exception is the line
                                `(threw: <its first line>)`

`listeners` counts a registration as the DOM does — its event, its
listener and its capture flag — so adding one twice is one; a `once`
listener stops counting when it fires and one with a `signal` when the
signal aborts. The driver's own `error` listeners are not counted.

**Full screen is scripted**, in both DOMs: happy-dom has no Fullscreen
API, and headless Chrome refuses every request, because a page's click is
untrusted. The driver gives the page `requestFullscreen`,
`document.exitFullscreen`, `document.fullscreenElement`,
`document.fullscreenEnabled` and `navigator.userActivation`. Each change is
logged `(fullscreen: #<id>)` or `(fullscreen: none)` and fires a bubbling
`fullscreenchange` at the element before the promise settles; a refused
request is logged `(fullscreen refused: #<id>)` (`browser/tea/Fullscreen`).

**Steps before the program loads.** The `url` and `store` steps a script
begins with run before the program's modules are imported, each a heading
with nothing under it, then `-- load`: how a fixture starts a page at an
address or with something stored. Every page starts with empty storage.

**The page's clock is virtual.** The driver replaces `setTimeout`,
`clearTimeout`, `setInterval`, `clearInterval`, `Date.now` and
`performance.now` before the program loads: `Date.now()` and
`performance.now()` are 0 until an `advance` step moves them
(`browser/tea/ClockElapsedAdvance`), and a
timer fires only when an `advance` step reaches its time — an interval at
each of its times, as one timer that `timers` counts once — so a debounce of 250 ms costs no wall-clock time and
a fixture about timing is deterministic in both DOMs. So are the page's
frames: the driver replaces `requestAnimationFrame` and
`cancelAnimationFrame` too, in Chrome as in happy-dom, and a callback runs
only when a `frame` step draws a frame — so a fixture counts the frames a
page asks for, and an idle page's `frames` reads 0
(`browser/tea/AnimationFrames`, `boundary.md` §9.8.18 (g)). `advance` and
`frame` settle the page, as below, after each timer they fire and after
each frame `frame` draws, before the clock moves on or the next timer
fires: the work a timer or a frame set going runs with the clock at its
time, and may set the next timer (`browser/tea/AdvanceSettlesEachTimer`).
A streamed `respond` settles the page before each chunk and before the end
of the body, so the work one chunk set going, and the work that work
queues, runs before the next chunk arrives
(`browser/tea/RespondSettlesEachChunk`).

**A step's page is the page once all the work core's scheduler queued for
the step has run, in both DOMs.** The driver does not wait for work a page
starts outside that scheduler: a `window.postMessage`, a
`BroadcastChannel`, a worker's reply or a `requestIdleCallback`. It does
wait, 2 ms at a time and 10 s at most, for a host promise it counts from
its call to its settling: a `data:` fetch, its finite response-body
reads and each `read()` of its body's reader
(`browser/inline/HttpTrackedDataReads`), an image's `decode()` and
`createImageBitmap()`
(`browser/tea/WebGpuInputs`), and Chrome's own WebGPU, with `--webgpu`
or without (`docs/design/webgpu.md` §10; `browser/inline/GpuAdapterAsks`).
One still pending after 10 s fails the step. A page has settled once its
microtasks have run and a turn of the event loop has passed with no
continuation of core's scheduler left to run. The scheduler runs 64
tasks a turn and goes on in a `setImmediate`
under happy-dom, and in a message to a `MessagePort` in Chrome, which has
no `setImmediate`; so the driver takes more turns while a `setImmediate` is
pending, or while a message the page posted to a `MessagePort` is not yet
delivered, which the driver counts from the post to the delivery. A step that starts more
fibers than 64 therefore shows them all run
(`browser/tea/SettlesManyFibers`).

**A turn is one task of the host's event loop, and it waits for no real
time.** The driver queues it in the queue core's scheduler goes on in: a
`setImmediate` under happy-dom, and in Chrome a message to a
`MessagePort` of the driver's own, which the prelude makes before the page
runs and does not count. A turn guarantees three things. It is a task and
not a microtask, so every microtask queued before it has run when it runs.
The host can run the tasks queued before it: under happy-dom every
`setImmediate` queued before it has run. And it is the host's own, taken
before the page runs, so a page that replaces `setImmediate` or
`MessageChannel` does not change it. A turn does not guarantee where it falls
among the scheduler's tasks: the count of what is pending decides when the
page has settled, not the turn, so a turn that runs before a continuation
costs one more turn and does not change the page. For the work the driver
counts, a step's page therefore does not depend on how long a turn is. A
turn does not wait for a timer of the host, for an answer from the
network, or for anything else that becomes ready in real time; this
includes happy-dom's own zero-delay timers, which carry its
`window.postMessage`, `hashchange` and `FileReader` events. A turn is not a
`setTimeout(…, 0)`: Node holds that to 1 ms and Chrome holds a nested one
to 4 ms. A `frame` step settles after each frame it draws, so a page of
many frames would wait mostly on that floor (`browser/tea/BallMachine`
draws 340).

After 1 000 turns the driver stops waiting and fails the step: `Error: the
page still had a setImmediate to run after 1 000 turns` (`a message to
deliver` in Chrome), `core's scheduler never ran dry` — a `throws` step
too, which does not take the cap for the throw it expects. The step fires
no later timer, frame or chunk, and a later settle of that page waits one
turn, so a page that keeps the scheduler busy forever costs one capped
settle — 1 000 turns, which add no real time to the scheduler's own work —
and not one per timer. (Such a page also grows core's queue without end,
and V8 refuses the queue's array, `RangeError: Invalid array length`, after a few
seconds of work.) A message that is never delivered keeps the count above
zero, so the next settle reaches the cap. Five things leave a message
undelivered: a port the page never starts, a port closed (`close()`) with
a message still queued, a post on a closed port, a post after the other
port closed, and a post to a port that was transferred, whose new object
the driver does not listen on. The count holds only while the ports stay
in the page, so a post that transfers a counted port — to a worker, a
frame, another port or `structuredClone` — fails the step at once. A
message event a script dispatches is not a delivery, and a message that
arrives with nothing counted fails the step. A service a program waits on
(`Http`, a search API) is faked with a record of functions that sleep on
this clock (`boundary.md` §9.8.9).

**The page's `fetch` is scripted.** The driver replaces `fetch` before the
program loads, as it replaces the clock. Each call is logged when it is
made — `(fetch <n>: <METHOD> <path> <headers> [<body>]
[credentials:<mode>])`, the headers as JSON by lower-cased name (a multipart
boundary written `…`), a text body as a JSON string, a `FormData` one as
its entries (a file's as its filename, type and size) and a buffer as its length — and stays
pending until a `respond` or `fail` step answers it. A buffer or a file is followed by a line with
the bytes a server would receive, read from the DOM's own encoding of the request: `(fetch <n>
carries <bytes>)`, or `(fetch <n> carries "<name>" "<filename>" <type> <bytes>)` for each file.
The request and the answer are the DOM's own `Request` and `Response`. An
abort of a pending request (or of a body still streaming) rejects it with
the signal's reason, as the host's `fetch` does, and logs `(fetch <n>
aborted: <the reason's name>)`, so a cancelled `Restart` and a timeout are
both visible. A `data:` URL goes to the host's own `fetch` and is neither
numbered nor logged. The driver waits for that fetch and its finite body
consumption methods (`text`, `json`, `arrayBuffer`, `bytes`, `blob`,
`formData`) before it takes the snapshot. It observes the original
promises and preserves their results and rejections. Scripted requests
remain pending for their explicit `respond` or `fail` steps. A scripted
request still pending when the script ends fails the case, so no fixture
forgets one.

**The page's `WebSocket` is scripted** (`boundary.md` §9.11 (l)), as its
`fetch` is, in both DOMs. Each `new WebSocket` is logged as it is made —
`(socket <n>: <path> [<protocols>])`, the path alone when the socket's host
is the page's — and stays connecting until a `socket <n> open` or `socket
<n> fail` step answers it. What the page sends and closes is logged:
`(socket <n> sent: "<text>")`, `(socket <n> close: <code> "<reason>")`, and
`(socket <n> close)` for a close with no code. The constructor, `send` and
`close` throw what the standard says they throw for what they are handed,
so a platform that hands the host something it refuses meets the host's
own exception. A message that arrives while the page closes the socket is
dropped, as the host drops it, and logged. A socket still open when the
script ends is not a failure: a page that keeps one is the normal case. Chrome ends a connection whose
network dropped with `close` 1006 and no `error`; a script writes that as `socket <n> close 1006
""`, which is clean, since the page module does not read `wasClean`.

**A page against a real server.** With `--server=127.0.0.1:<port>`
(happy-dom only), the page driver opens the page from that address and gives
it happy-dom's own `WebSocket` (which wraps the `ws` library) in place of the
scripted one, so a socket the page opens to `/chat` reaches the server there.
Node's `WebSocket` (undici) cannot serve, because it calls `unref` on what
`setTimeout` returns, and the page's virtual clock returns a number. Each socket is still
numbered and logged, and the scripted `socket` steps are refused. What the
host's socket does is held, in order, and reaches the page only in a `socket
<n> wait` step, each event in a task of its own, so a snapshot never depends
on when the server answered. The socket's `bufferedAmount` is the host's at
the time the page reads it, so no golden shows it (#632).
`--wait-handshakes` tests that: after each step, the driver waits until the
host has answered every socket's handshake, and lets the page settle again
before the snapshot. The line of each step the driver has run goes to file
descriptor 3. The serve driver's `page` steps start it so, with the program
under test's port (`tests/blackbox/chat_example_test.zig`, `boundary.md`
§9.11 (l)).

**The page never leaves its document.** A navigation the page starts to
another document — `location.assign`, `replace` or `reload`, a write to
`location.href`, and so a successful `load` — is stopped as it starts and
logs `(the host leaves the page for "<url>")`, the address written as the
fetch log writes one; the address stays, and no event of the page's
fires — Chrome's Navigation API reports the cancel, `navigateerror` with an
`AbortError` on `navigation`, which no platform reads
(`browser/tea/NavigateCommandsLeave`). A navigation inside the document (a
fragment, `pushState`) runs as the host runs it. Chrome would load the new
document, which the driver cannot follow, and happy-dom, whose window
loads nothing, would change only the address. The page's history begins
at the page in both DOMs, so a `back` past its first entry does nothing.
A refused `load` is a value and is shown.

**The page is an `http` page with fixed entropy.** Its address is
`http://127.0.0.1:8000/_page.html` in both DOMs, so `Url.fromString`
reads it and a fixture may show `location.href`
(`browser/inline/ApplicationUrlKept`): the address is the same on every
machine. Chrome loads the page, and the program, from a server the driver
starts on a port it picks; each page has a browser context of its own
whose proxy is that server, which answers for `127.0.0.1:8000`, so pages
run in parallel and nothing listens on port 8000. `crypto.getRandomValues`
is a fixed sequence, so a program that seeds `Random` from it is
deterministic.

A selector is one CSS selector without spaces and must match an element.
The two lines in parentheses are logged when the step's own task ends,
before any microtask it queued, so what the page logged before them ran in
that task and what it logged after ran later: that is how a fixture shows
five messages rendering once, or `flush` rendering at once. The page
settles between two characters of a `type`, as between two keystrokes, so
a controlled input shows whether it was reconciled before the next one.
The program runtime is the module the entry file imports `run` from.
The golden is the transcript: `-- load`, then `-- <step>` for each step,
each followed by what the page logged (`console.log: …`) and then
`document.body`, one node per line, text and attribute values as JSON
strings, a form control's live `.value` (and `.checked`) after its
attributes, `:focus` on the focused element — or `(the DOM did not
change)`. An uncaught exception in the page outside a `throws` step (which
must throw, and records each exception instead), and a step that cannot run,
fail the case with the step, the message and where it was thrown; they
are never a golden. `<name>.release-expected` works as in `run/`.

**Listener subscriptions both ways.** A development build of a page whose
subscriptions include a listener (`Sub.on`; `boundary.md` §9.8.5) carries a
test hook, and such a build is run a third time, copied to `out-fiber/`
and loaded with `--fiber-page`, which sets the hook before the program
loads: every listener then runs in a fiber, as every subscription did
before listeners needed none. Its golden is the development build's, which
it never blesses, so each such page shows that the two paths cannot be told
apart; its run hash is a third line, `dev_fiber`. A build without the hook
— no listener subscription, or `--release` — runs as before. Under
happy-dom an exception a microtask throws escapes to Node; the driver
reports it to the page's `error` listeners, as a browser does, so a page
that shows the error it was stopped by (`boundary.md` §9.8.10 (c), the
development crash screen) shows it in both DOMs.

**Which DOM.** The gates run the page in Node under happy-dom,
`tests/browser/happy-dom.mjs`: one vendored, checksummed file that
`tests/browser/vendor.sh` regenerates from pinned versions, so the gates
need neither a browser nor the network. *Added 2026-10-18:* happy-dom's HTML parser closes
elements the standard leaves open, so the driver, given `--parser=tests/browser/parse5.mjs` (the
harness always gives it under happy-dom), builds the tree of every `insertAdjacentHTML` string,
and of every string set as the `innerHTML` of an element other than a `<template>`,
with parse5, the standard's algorithm: a page then shows the tree a browser builds
(`browser/inline/EndTags`). `tests/browser/vendor-parse5.sh` bundles it, offline, from a local
npm install, checksummed and pinned like happy-dom. Compiling it costs about 100
million instructions, so the driver keeps V8's code cache in the
checkout's `zig-out/browser-driver-cache/` — never in `/tmp`, where every
worktree's copy of happy-dom was an entry of its own and the cache once
filled the disk. Node keys an entry by the file's path, and each page
program is compiled from a directory no later run repeats, so the driver
prunes the cache as it starts (`tests/browser/compile-cache.mjs`): once it
holds more than 1 024 entries, it removes the old ones — those older than
an hour — among the first 128 it reads. A run never reads more than 1 025
names, so what a page spends on pruning does not grow with the cache: a
fuzz sweep leaves about 116 000 entries, which the gates' runs then clear
128 at a time. Deleting the directory is always safe; a missing entry is
compiled again. `zorg build test-browser` runs the
same fixtures in one headless Chrome (a fresh target per page) against the
same goldens, with no page fuzz and no value-fuzz case; Chrome comes
from `-Dchrome=` or `PATH` (`nix develop
.#browser`). `tests/blackbox/browser.zig` has the measurements behind the
choice. Where the two DOMs are known to differ, a fixture that reaches the
difference carries a `<name>.chrome-expected`, which `test-browser`
compares instead of `.expected`. The differences known today:

- the HTML parser: after a misnested `</p>` (`<p><div></div></p>`),
  Chrome makes an empty `<p></p>` and happy-dom does not; and inside an
  SVG `<foreignObject>`, an HTML integration point, Chrome makes HTML
  elements and happy-dom SVG ones (`browser/dom/SvgDrawing`);
- a write of an input's `type`: Chrome sanitises the input's value again
  (a text input that shows `abc` and becomes a number input shows
  nothing), and happy-dom sanitises only at a write of the value. So a
  page that makes such a change keeps `abc` under happy-dom where the same
  page built anew shows nothing, which the value fuzzer reports
  (`browser/inline/ControlledType` changes the `type` the other way only);
- event loop order: the page runs on Node's event loop, so the order of
  timers, `MessageChannel` messages and I/O against each other is Node's;
  a fixture about scheduling order belongs to `test-browser`. Frames are
  not among the differences: both DOMs draw only the driver's virtual
  frames (`frame`);
- layout: happy-dom lays nothing out, so sizes and positions are zero,
  with one exception for `getBoundingClientRect`. An element is placed
  when an allow list leaves nothing else that can move or size its box:
  - the document has no style sheet, and no `style` or `link` element;
  - the element is a `div` or a `span`. Its inline style sets
    `position: absolute` or `fixed`, and `left`, `top`, `width` and
    `height`, each written as `Npx` or `0`. `width` and `height` are not
    negative;
  - each ancestor is an `html`, `body`, `main`, `div` or `span`;
  - the element and each ancestor are HTML elements with no `hidden` or
    `popover` attribute. Their inline style names no property but
    `position`, `left`, `top`, `width`, `height` and `touch-action`, and
    names each one once;
  - the element is in the document, not in a shadow tree.

  happy-dom keeps a declaration only for a property that it knows, so the
  names come from the text of the `style` attribute, as written: an
  unknown name, a `-webkit-` alias or a name in another case (`LEFT`)
  there refuses the element. A later `style.setProperty` writes that text
  again without the unknown name, so the driver marks the element each
  time it reads its `style` and the text has such a name, and a
  `setProperty` whose name, as given, is outside the list marks it too. A
  marked element keeps the box at 0. The marks see the two writes that
  the runtimes make: the `style` attribute and `setProperty`. They do not
  see `cssText`, an assignment to a style property (`style.left = …`),
  `attachShadow` or `element.animate`, so a platform that starts to use
  one of these adds it to the driver's list.

  A placed element gets the box that Chrome gives it on a page that is
  not scrolled: from the viewport for `fixed`, and for `absolute` from
  the box of the nearest ancestor whose inline `position` is not
  `static`. That ancestor must be placed too. When there is none, the box
  is from the page's origin. Any other element has the box at 0. So under
  the gates, `browser/tea/PointerInput` and
  `browser/dom/PointerEvents` see `Html.localX` subtract the box of the
  element that has the handler;
- CSS values: a property the page sets through `style.setProperty`
  goes back into the `style` attribute as each DOM serialises it. A
  colour is `rgb(…)` in Chrome and as the page wrote it in happy-dom
  (`browser/tea/BikeWars`: `#222` is `rgb(34, 34, 34)` in Chrome). A
  number has at most six decimals in happy-dom, as CSSOM says, and six
  significant digits in Chrome (`browser/tea/Sternhalma`:
  `275.75128869403574px` is `275.751289px` in happy-dom and `275.751px`
  in Chrome). Chrome writes a large number with an exponent:
  `1234567.5px` is `1.23457e+06px`, and happy-dom keeps it;
- the `style` attribute: Chrome makes it from the element's inline style
  declaration when the attribute is read, so it is last in the attribute list
  when the page set `class` after `style` (`browser/inline/Holes`: the
  `class` is listed first), and `removeProperty` leaves `style=""` on an
  element that has no declaration (`browser/inline/StyleList`,
  `ListsInRows`, `ListsHeldAsValues`). happy-dom lists the attributes in the
  order the page wrote them and keeps no empty `style`;
- leaving the page: happy-dom sees only a navigation through `location`,
  so a form's submission, `window.open(url, "_self")`, a link activated
  outside the `click` step (a `press`, a script's `a.click()`) and
  `history.go(0)` do nothing there, where Chrome logs `(the host leaves
  the page for …)`; for a navigation to a fragment the page makes, Chrome
  fires `popstate` and happy-dom does not, so a follower of the address
  hears it in Chrome only (`browser/tea/NavigateFragment` has none); and
  for an empty fragment (`#`), Chrome adds the `#` to the address and
  fires `popstate` and `hashchange`, and happy-dom does nothing at all —
  the `location` step prints the same, since `location.hash` is `""` in
  both;
- steps dispatch untrusted events in both DOMs, and `key` types nothing —
  except `press`, a `trusted` `pointer` move and the focus events a
  `focus()` or `blur()` call fires, which are trusted as Chrome makes
  them: Chrome's `press` is its own click (or right-click) and its move
  its own mouse move, sent through `Input.dispatchMouseEvent`, and
  happy-dom, which has no `isTrusted`, is given one that is true for
  exactly those. A move in Chrome also sends the over, out, enter and
  leave events of the elements that the mouse crosses, and happy-dom's does not, so a page that a
  `trusted` move drives has no handler for those events. The
  emulation is dispatched from the driver's stack, so where Chrome runs
  microtasks between two listeners of a user's click, happy-dom does not:
  a fixture shows what the runtime does at a listener's end, not what the
  host does after it. A microtask a click's listener queues therefore runs
  before `(a later listener ran)` in Chrome (HTML's microtask checkpoint
  after a callback the host ran) and after it under happy-dom
  (`browser/tea/FocusInFlush`);
- `Headers`: happy-dom iterates names as they were written, where the Fetch
  standard and Chrome lower-case them, so a fixture that shows headers
  lower-cases them itself (the fetch log does);
- a request's method: the Fetch standard (and Chrome) upper-cases only
  `DELETE`, `GET`, `HEAD`, `OPTIONS`, `POST` and `PUT`, happy-dom every
  method, so the fetch log normalises the method the page asked for as the
  standard does;
- a link followed: happy-dom follows an `<a href>` when the click bubbles
  through it, before the window's listeners run, so a window listener that
  prevents the default (the link guard of `Browser.Navigation`) is too late
  for a click on an element inside the link; Chrome follows it after the
  dispatch, as the standard says. happy-dom then changes the address without
  loading anything, so a fixture shows the address before such a click;
- `history.back()`: happy-dom fires the `popstate` at once, in the step's
  task, Chrome in a later one; the `back` and `forward` steps wait for it.
- frames: happy-dom loads a frame's `srcdoc` and fires its `load`, but it
  runs no script of the frame, whatever the frame's `sandbox` says. It
  loads no `src` and fires no `load` for a frame without a `srcdoc`. So
  under the gates no frame posts, and `posted` logs `(no frame posted)`;
  Chrome runs the scripts that the frame's `sandbox` lets run
  (`browser/dom/IframeSrcdoc`). happy-dom also lets the page read a
  sandboxed frame's document, which Chrome gives an opaque origin.

**Run hashes** work as in `run/`, the digest covering the DOM's name and
checksum, the driver and the steps as well. `test-browser` never skips and
never records.

**The `dom` lowering's fixtures** (`backend.md` §15.10) are under
`browser/dom/`, files and projects alike, and are built with
`--platform=browser`; those under `browser/tea/` are built with
`--platform=browser-tea`, The Elm Architecture written in beni over it.
`emit/dom/` and `emit/release/dom/` are `emit/`
fixtures built the same way, the shapes of what the lowering emits, and
`emit/release/tea/` holds release applications built for `browser-tea`,
their golden `_main.mjs` whole. The
steps, the transcript, the run hashes and `test-browser` are the kind's
own. The differential oracle against dom-expressions' fixtures is a
separate, DOM-free comparison of template strings and walks:
`tests/oracle/`, run by `tests/blackbox/oracle_test.zig`.

**The `direct` lowering was retired on 2026-10-19** (issue #423) with the `browser-direct`
platform; git history is the reference. Its pages are `browser/tea/` pages, built for
`browser-tea` alone; its ownership fixtures read on `browser-inline`; its refusals that are not the lowering's are under
`build/bad/inline/`, `build/bad/everywhere/` and `check/bad/inline/`.

**The `inline` lowering's fixtures** (`docs/design/browser-inline.md`) are
under `inline/` of four kinds, built with `--platform=browser-inline`, or for
a project's own `platform/` layered on it: `emit/inline/` and
`emit/release/inline/` application builds, their goldens in tea-inline's
shape (the release file whole, so a byte of `core/Task`, `core/Dict` or a
message object that creeps in shows); `build/bad/inline/` projects for what
the lowering refuses, each class of `browser-inline.md` §5; and
`browser/inline/` pages, built for that platform alone, development and
release.

**Prerendered pages** (`docs/design/prerender.md`, slice P1) are under
`prerender/` of two kinds, projects built for `browser-inline` whose `main`
says `Browser.prerender`, with a `PATH` that holds the suite's `node`, which
runs the prerender tree. A `browser/prerender/` project carries its own shell
(its `beni.json` names it in `"html"`), `{{view}}` inside the element its
program mounts at, and is built four times: development and release, each
prerendering and with the hidden, test-only `--no-prerender`, which builds
the program as if `main` did not say so. Every page a prerendering build
writes is a golden under `_expected/`, by its path below `--out`
(`_expected/index.html`, `_expected/blog/hello.html`), one for both modes,
and the build must write no other. Every build's page is opened on the file
it wrote that a static host answers the script's address with — its first
`url` setup step, `/` without one: a path's `.html`, a directory's
`index.html`, else the root `index.html` (`prerender.md` §7.4) — the driver's
`--html-page`: its body and the body's attributes, parsed by parse5 under
happy-dom, its module and `src` scripts left out and its inline scripts run — and runs `_expected.steps` against the one
`_expected.expected`, so the page from the shell with no view and the
prerendered page give one transcript. No build may leave its prerender tree,
`.<out>.prerender`. A project that holds `_expected.webgpu` (its reason) draws with a
real adapter: `zorg build test-webgpu` runs it too, beside `browser/gpu/`, and compares all
four builds with one golden, `_expected.webgpu-expected`, which a blessing run of
`test-webgpu` writes from the first build (`browser-capability-base.md` §6). The gates
compare its page with no adapter against `_expected.expected`. `build/bad/prerender/` projects are refused
prerendering builds: an `init`, a `view` or a route list that is not pure, a
render that throws, a shell without `{{view}}` or with two, a route that
breaks §7.4's rules or two that write one file, an application with no
`"build"."origin"`.

*Since slice P2a* the client of a prerendering build takes the page over
(`prerender.md` §6), and the kind checks it:

- **No element is replaced.** The driver marks every element of a page
  opened on what its build wrote before the program loads, and as soon as it
  has mounted checks that every element marked is still in the page and that
  the mount made none. A page whose unit is to be mounted fresh says so with
  the setup step `fresh`, and the check is then that no element of the
  prerendered unit is left. A page with no prerendered unit checks neither.
- **The normalisation.** A page taken over keeps two differences from one
  mounted fresh, which the program cannot see (§6.1, §6.2): a control's
  state is attributes as well as properties — an input's `value` and
  `checked`, an option's `selected`, a textarea's text — and a hidden arm's
  anchor is its comment `<!--n-->` where a fresh mount keeps an empty text.
  So on a page opened on what its build wrote the transcript leaves those
  attributes and a textarea's children out, the properties being printed
  anyway, and prints a comment whose text is a number as the empty text
  `""`.
- **A page the host changed.** The setup steps `inject <selector> "<html>"`,
  `retag <selector> <name>` and `remove <selector>` edit the prerendered unit before the program
  loads, as an extension or a CDN does; on a page with no unit they do
  nothing.
- **A build whose page differs on purpose.** A prerendering build may have
  its own golden, `_expected.dev-prerender-expected` or
  `_expected.release-prerender-expected`, and its own steps beside it,
  `_expected.dev-prerender-steps` or `_expected.release-prerender-steps`:
  a development build that warns before it mounts fresh, or whose mount
  faults (`WrongPlace`). The other builds keep the
  one `.expected`.

*Since slice P2b* a prerendered page whose program listens holds a capture
script (`prerender.md` §6.5), which the driver runs where the page holds it,
`document.currentScript` the element, as the parser runs it. **Input before
the takeover** is the setup step `early <step>`, where the step is a `click`,
`input`, `set` or `event`: it acts on the page after its inline scripts ran
and before the program loads, as a user does, and on a page with no
prerendered unit it does nothing. So a fixture's prerendering builds, which
deliver it, have goldens of their own (`EarlyInput`), and a page mounted
fresh drops it (`EarlyFresh`).

*Since slice P4* a project may be a **data site** (`prerender.md` §8): its
`beni.json` names its site's paths in `"build"."paths"` and its data
program's in `"build"."data"` (`DataBlog`: `src/`, `data/`, `shared/`,
`posts/`), and a project with no `.beni` file at its root is built from
those. Every build runs the data program — the `--no-prerender` ones too,
which write each page with its script and no view — and none may leave its
tree, `.<out>.data`. The driver keeps a page's
`<script type="application/json">` and does not run it, and does not mark
it, since the mount takes it out. Three more checks:

- **A script a host changed.** The setup step `retext <selector> "<text>"`
  replaces an element's text before the program loads, on any page, with or
  without a unit (`DataTampered`).
- **A `--no-prerender` build whose page differs on purpose** has its own
  golden, `_expected.dev-noprerender-expected` or
  `_expected.release-noprerender-expected`.
- **A build that warns.** A project with an `_expected.diag` builds with
  exactly those warnings, the same in every build, in place of building
  silently (`DataIgnored`).

`emit/prerender/` and `emit/release/prerender/` are built the same way, for
`browser-inline`, each `main` saying `Browser.prerender`, as `emit/inline/` and
`emit/release/inline/` applications: their goldens pin the hydrating mount.

Every enforcing `build/bad/` project — on every chain but one on
`browser`'s `dom` lowering — is also checked for its release refusal: built again with
`--release --allow-debug`, it must be refused with the same diagnostics and
nothing written (`--allow-debug` because `Debug`'s own refusal is
`build/bad-release/`'s claim). `check/bad/inline/` fixtures are checked with
`--platform=browser-inline`, so the ownership checker enforces there.

**`build/bad/everywhere/`** projects are built for `browser-inline`: the
ownership checker's refusals, apart from any lowering's. They were built on
its copying twin with the hidden `--ownership-everywhere`, which was the same
build; both went when every chain but `browser`'s `dom` came to enforce
(`backend.md` §4, amended 2026-12-23). **The copying build** that an
enforcing `build/bad/` project of the ownership checker's codes had beside
it, and the `_expected.copying` file that named one, are retired with them:
no chain that enforces builds without enforcing.

**The page fuzzer** (`docs/design/browser-direct.md` §8.3 and its
2026-10-09 amendment, `tests/browser/fuzz.mjs`) runs on every
`browser/tea/` and `browser/inline/` page (`browser-inline.md` §8.3, amended
2026-12-10), its development build against its release build: one
seed of thirty random steps, the two pages compared after each — the body,
the properties it does not print, the title, the address, the storages,
every logged line but those the pair may differ on, the errors — in the
driver's process after the fixture's pages. A difference fails the case
with the seed, the step, the sequence shrunk, and what differs; a
sequence of view events is printed as a `.steps` script, the red-first
fixture of the defect. A fuzz that agreed has a digest of its own in the
run-hash cache. `zorg build fuzz` runs fifty seeds of sixty steps.
Every `browser/tea/` and `browser/inline/` page has a value-fuzz case of its own as well,
`<page> [value fuzz]`, budgeted apart from the page's: it builds the two
`--fuzz` builds, development and release, dumps the message types and
fuzzes them, messages as values included, with a digest of its own beside
the page case's own fuzz of view events (`browser/tea/TypedInput`). There
is no opt-in (the owner, 2026-10-28, #881). A page that cannot be fuzzed
is a line `<page>: <reason>` of the `no-value-fuzz.txt` beside it (a
project by its directory's name), and the file fails closed: a line that
names no page, or gives no reason, fails the walk, so a page that comes
back is fuzzed until someone writes down again why it cannot be.
The page fuzz and the value-fuzz cases run under happy-dom in the gates
and not in Chrome: `zorg build test-browser` runs each page's pages and
no fuzz (the owner, 2026-11-09, #2340). The fuzzer cost about half of the
Chrome job's CPU.

**`emit/release/split/`** — release applications, whose golden is
`_main.mjs` whole — are built with `--platform=browser`, the `dom` lowering
over a markup runtime that is the beni module `Rt` and a hand-written file
importing it (`boundary.md` §9.2, *A runtime module*): what a page ships once
program and runtime are specialised together (`backend.md` §9). The pages
of `browser/dom/` and `browser/tea/` run the same runtime.

`bir/` files whose name starts with `core_` are run with `--core` so that
`foreign` declarations are legal (`language.md` §5.4).

`check/good/`, `check/bad/` and `dispatch/` fixtures under a `markup/`
subdirectory — files and projects alike — are run with `--platform=html`, so
their markup is typed against the HTML vocabulary (`checker-v2.md` §25).

Every fixture is **one idea, as small as the idea allows**, with a `--`
comment on its first lines saying what it proves. In `parse/bad/` the comment
also names the expected diagnostic code(s) and their `line:col`, so a blessed
golden can be checked against the intent before it is committed. A few
fixtures cannot hold a comment without changing what they test (an empty
file, a file that is only `"`); those have a sibling `.md` note instead.

File names are `UpperCamel.beni` because the module name is derived from the
path and each segment must be a valid upper identifier (`language.md` §1);
`parse/bad/invalid_module_path.beni` is the one deliberate exception.

Fixtures whose bytes cannot be typed (invalid UTF-8, a bare `\r`, a tab, a
control character, CRLF endings, a 1 MB line) are generated by a small Python
one-liner so the bytes are exact; the generating script is not kept, the
bytes are what is tested.

## The port ledger

`browser/ported.txt` is the ledger of the port to `browser-inline`
([`plans/966-port.md`](../../plans/966-port.md) §4, slice C0). It has one line
for every page of `browser/tea/` and `browser/dom/`, and for every other
fixture or registry that names `browser` or `browser-tea`, the two platforms
that go. Slice F2 deletes them, and the check refuses F2 to delete an item
whose line still says `blocked`. A fixture "names" one when:

- its directory builds for it (`browser/managed/`, `emit/dom/`,
  `emit/release/dom/`, `emit/release/tea/`, `emit/release/split/`,
  `build/bad/tea/`, `build/bad/managed/`);
- its platform layers on it, through the chain of `platforms` in the
  manifests (`tests/oracle/dom/` is on `tests/platforms/oracle`, a project's
  own `platform/`; `browser/gpu/` was on `tests/platforms/gpu` until A10
  re-based that platform on `browser-inline`);
- an ownership fixture's `.platform` file has a token that does;
- it is a `build/bad/` golden that tells the developer to build for
  `browser-tea` (slice F0 changes the text). `Browser.Worker` is a module of
  `browser-base` since A9, so a golden that names it no longer counts;
- it is a fixture of `tests/pending/ownership/` with such a platform, a golden of
  `tests/pending/build/` that says so in its text, one of `tests/oracle/dom/`,
  or one of the four registries `port_registries` names in `corpus_test.zig`.

A line is `<key> | <state> | <status> <reference>`. The key is the path from
`tests/`, with the `.beni` of a single-file fixture left off
(`corpus/browser/tea/Hello`). The state is the measured state of the item,
in the words of the plan's §2.2 for a page: `passes`, `form-only`, `differs`,
`refused (G1 markup values)`, `steps use flush`, `own platform`. The
`(parity net off)` mark says that the plan's measurement had the v1/v2 parity
net turned off, so C1 measures that item again with it on. For the fixtures of
§2.3 the state is the plan's measurement of the group. The status is one of:

- `moved <target>`: the item is covered by a fixture that `browser-inline`
  builds. The target is a path from `tests/` to a `.beni` stem or a project of
  the same kind as the item (the same `corpus/<kind>`), under an `inline`
  directory (a page's, also `prerender`), with no `..`. A page's target needs
  its `.expected` golden too (`corpus/browser/inline/Hello`). The target may
  also be the item's own key: the item stays where it is, and the check holds that it is there and
  that it no longer names an old platform (a slice re-based its
  platform, or moved what it named, as A9 did for the worker fixtures). A
  slice that rebases a whole directory where it is, as A10 did for
  `browser/gpu/` (its platform, `tests/platforms/gpu`), moves each item to
  itself in the same pull request; the check needs no change for it.
- `blocked <slice>`: one slice that moves fixtures, an id in the first column
  of a table in `plans/966-port.md`: `A1`–`A10`, `B1`–`B7`, `C1`–`C5` or `F0`.
  `C0`, `D1`–`D3` and `F1`–`F3` move nothing and are refused.
- `retired <document> §<section>`: a section of a file under `docs/design/` or
  `plans/` (`966-port.md §1`) that records the owner's decision to drop it.

The corpus walker checks the ledger in the `browser/` kind, in under a
second. It fails, with the line, on an item with no line; a `blocked` line
whose path does not exist; a line without a state or a reference; a `moved`
target that is not an inline fixture of the item's kind; a `blocked` slice
that is not in the plan or moves nothing; a `retired` line that names no
section of an existing file; and a key twice. A line for an item that is gone
stays when it is `moved` or `retired`, the record of where it went. A
`blocked` line for a gone item fails: slice F2, which deletes the old pages,
cannot delete one before its line says where it went. Deleting the line is an
edit of the gate and shows in the diff. A slice that moves a page changes its
line from `blocked` to `moved` in the same pull request; a new page on an old
platform needs its line when it lands. `BENI_PORT_PLAN` names the plan for a
harness test's corpus; the build pins it empty.

## Hang guard

Every corpus case has its own 120-second wall-clock timeout, including each
value-fuzz or platform case independently. A timeout fails and names the case.
A corpus kind is a suite and has no shared deadline. Performance claims belong
in `test-perf` and `bench`.

## Golden discipline

These rules are copied from `.claude/skills/write-tests/SKILL.md` and are the
reason this corpus does not rot the way Elm's did:

- **A `bad/` fixture without a `.diag` file is a failure, not a pass.** Elm's
  `bad/` fixtures asserted only "this failed to compile" — never *which*
  error. We assert the whole diagnostic list: code, severity, span, title,
  message.
- **Goldens come from real runs, never from hand-writing.** Bless with
  `BENI_WRITE_EXPECTED=1 zorg build test-blackbox`. The failure message says
  so. The value is fully materialised before any golden is written, so an
  error cannot truncate a golden to empty.
- **Check every blessed golden against the fixture's intent comment** before
  committing it. Blessing records what the compiler *did*, not what it
  *should* do; the comment is the claim, the golden is the evidence.
- **Goldens carry no positions** unless `--positions` is passed, so a
  formatting change to a fixture does not churn its `.ast`.
- **A golden diff is a review item, not noise.** If a change to the compiler
  changes many goldens, that is information about the change.
- **One value of a build is masked in an `emit/` golden: the build part of a
  worker fingerprint.** A fingerprint is `"<build>-<root>"`, two 16-digit
  hashes, and its build part covers the bytes of every module in the graph,
  core and platforms included. Thus each change to `core/` or a platform made
  the goldens stale (#2285). `maskWorkerBuild` in
  `tests/blackbox/corpus_test.zig` reads the build part from the worker entry
  that the build wrote and writes `<worker-build>` in its place, in the
  `.js` and `.worker-entry.js` goldens, when it compares and when it blesses.
  It masks nothing else: the root part stays, and a page whose build part is
  not its worker's still fails. `tests/blackbox/platform_test.zig` proves
  that the build part changes when a module or a foreign sibling changes.
- **Never golden what running would prove.** The AST, diagnostic and BIR
  dumps here are shape claims that cannot be observed by running a program;
  semantic claims go in `run/`, whose `.expected` is what the emitted program
  printed under Node and not text the compiler produced. A change that alters
  emitted SHAPE but not behaviour leaves every `run/` fixture green; a change
  that alters behaviour fails one, by name.
- `fmt/` has three extra invariants checked mechanically: formatting an
  `.expected` again is a fixed point, `parse(fmt(s))` equals `parse(s)`
  modulo positions and the spelling of a last-argument lambda (its
  parentheses, or a `<|` before it, which the formatter moves between and
  which lower to nothing — `frontend.md` §11.5), and the input and the
  output carry **the same comments
  in the same order**. The last one is its own check — through
  `dump --stage=tokens`, by kind and text — because the AST dump carries a
  doc comment as `(doc …)` and drops a plain `--` one entirely, so a lost or
  reordered comment used to show up only as a golden diff at bless time.
- Abuse inputs are first-class: a hostile file must produce a diagnostic,
  never a panic, a hang or an OOM, and must leave no partial output behind.
- Determinism, and the interface format: the walker in
  `tests/blackbox/corpus_test.zig` passes no `--jobs` at all. The `--jobs`,
  round-trip and cache claims are made by a few hand-picked black-box tests,
  each on a small project built to reach one branch, not by a sweep over this
  corpus: `cache_test.zig` (a warm build is byte-identical to a cold one, a
  cache written at `--jobs=1` is read at `--jobs=8`, and the counters of a
  cold and a warm run), `iface_test.zig` (all three round trips on a build,
  and an importer's diagnostics through the record), and `build_test.zig`
  and `blackbox_test.zig` (a refused build, and every stream, at `--jobs=1`
  and `--jobs=8`).
- The corpus walker passes **`--no-cache`** to every `check` and `build`.
  Since M4-3 the cache is on by default (`frontend.md` §1) and these cases
  run with cwd = the repo root, so without the flag ~576 fixtures would share
  one `.beni-cache/` that survives between suite runs — and a golden compared
  against a run that may have hit an entry written by a different case, or by
  yesterday's build, is a golden compared against history. The CACHED path
  is covered where it can be controlled instead, by `cache_test.zig` and by
  `tests/blackbox/cutoff_test.zig`'s edit classes. `fmt` and `dump` take no
  cache flag at all and create no directory.
  `.beni-cache/` is in `.gitignore`: a cache is machine-local by policy and is
  never committed, and deleting it is always safe.

Ownership-report projects may also use `_expected.sources` for an unchanged
external application. The enforcing `check` and ownership dump use that same
source directory and the project's `.platform` entries; the intent `.beni`
file only lets the walker discover the project. Conduit pins its complete
report this way, independently of its still-pending document helper lowering.
