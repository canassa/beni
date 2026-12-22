//! Command-line parsing (docs/design/frontend.md §1).
//!
//! Pure: bytes in, a `Command` or a usage message out, no I/O — so the whole
//! surface is covered by the hermetic suite, and `main.zig` is only the
//! dispatch. Every usage error is a one-line message; `main` prints it to
//! stderr and exits 2. The wording is part of the black-box contract.
//!
//! ```
//! beni new    [--platform=browser-tea|node] <dir>
//! beni skill  [install [--link] [--force] <dir>]
//! beni build  [options] [--watch] [--platform=<name>] [<path>...]
//! beni serve  [build options] [--port=<n>] [--host=<address>] [--no-reload] [<path>...]
//! beni check  [options] [--platform=<name>] <path>...
//! beni fmt    [options] [--check] [--stdout] <path>...
//! beni dump   [options] --stage=<tokens|ast|bir|interface|raw|types|graph> [--positions] <file>
//! beni version
//! beni help
//! ```

const std = @import("std");
const Allocator = std.mem.Allocator;

pub const usage =
    \\usage: beni <command> [options] [<path>...]
    \\
    \\commands:
    \\  new      make a project that builds and runs: beni new [--platform=browser-tea|node] <dir>
    \\  skill    print where the skill for coding agents is; skill install <dir> puts it into <dir>/beni
    \\  build    compile to JavaScript for a platform; --watch rebuilds on every change
    \\  serve    build --watch, and serve the output over HTTP with live reload
    \\  check   parse, lower and resolve every module against core; report diagnostics
    \\  fmt      format in place, or --check to verify, or --stdout to print
    \\  dump     print one file's IR as text, or a directory's for some stages (--stage=tokens|ast|bir|interface|raw|types|graph|dispatch|writes|ownership)
    \\  version  print the version
    \\  help     print this text
    \\
    \\options (every command but skill):
    \\  --diagnostics=text|json   diagnostics on stderr as prose (default) or one JSON array
    \\  --self-profile=<path>     write a Chrome trace-event JSON file at exit
    \\  --jobs=<n>                worker threads (default: as many as the work keeps busy, at most the logical CPUs); output is identical for every n
    \\  --root=<dir>              the source root module names are derived from
    \\  --core                    treat the files as the core package (`foreign` declarations are legal)
    \\  --core-root=<dir>         read the core package from this directory instead of the embedded copy
    \\  --explain                 also emit unit_discarded, a `_ =` in front of a ⊤ (language.md §12.10)
    \\  --pattern-budget=<n>      work one `case` may spend proving exhaustiveness before it is refused
    \\
    \\check, build and serve options:
    \\  --cache-dir=<path>        keep checked modules between runs here (default: .beni-cache)
    \\  --no-cache                do not read or write a cache at all
    \\                            deleting the cache directory is always safe: rm -rf .beni-cache
    \\
    \\check options:
    \\  --platform=<name>         also load this platform package, exactly as build does; optional,
    \\                            and with it the sibling checks of a build run too
    \\
    \\build and serve options:
    \\  --platform=<name>         which platform supplies `main`'s type and the runtime (required,
    \\                            unless beni.json's "build" names it, as it does the paths)
    \\  --out=<dir>               output directory (default: beni.json's "build" "out", else out)
    \\  --library                 no `main` is required and no entry file is written; every exported name is a reachability root
    \\  --source-maps             a .map beside every emitted module, which embeds the source it maps
    \\                            (the default; with --release, only when given)
    \\  --no-source-maps          write no .map files
    \\  --release                 dead bindings out, short names, compact printing, joined consts
    \\  --watch                   keep running: rebuild whenever an input changes, until Ctrl-C
    \\  --poll-interval=<ms>      how often --watch looks for changes (default: 200)
    \\
    \\serve options:
    \\  --port=<n>                TCP port; 0 picks a free one (default: 8000)
    \\  --host=<address>          address to listen on (default: 127.0.0.1)
    \\  --no-reload               do not inject the live-reload script into HTML responses
    \\
    \\new options:
    \\  --platform=browser-tea|node   which template (default: browser-tea)
    \\
    \\skill options:
    \\  --link                    skill install: a symlink to the installed folder instead of a copy
    \\  --force                   skill install: replace a beni skill that is already at <dir>/beni
    \\                            <dir> is a harness's skills directory. One copy serves every harness:
    \\                              beni skill install ~/.agents/skills        Codex, Cursor, Gemini CLI, Copilot, opencode
    \\                              ln -s ~/.agents/skills/beni ~/.claude/skills/beni        Claude Code, the same copy
    \\
    \\fmt options:
    \\  --check                   exit 1 if any file would change; write nothing
    \\  --stdout                  print the formatted text instead of writing it
    \\  --to-unicode              convert ASCII notation to Unicode while formatting
    \\  --to-ascii                convert Unicode notation to ASCII while formatting
    \\
    \\dump options:
    \\  --stage=tokens|ast|bir|interface|raw|types|graph|dispatch|writes|ownership
    \\                            which representation to print (required)
    \\  --positions               include source positions
    \\  --platform=<name>         as check's, for the stages that resolve imports (interface, raw,
    \\                            types, graph, dispatch, writes, ownership); with bir and a
    \\                            platform's directory, lowers its modules; refused on the others
    \\
    \\exit codes: 0 no errors, 1 at least one error diagnostic, 2 usage or I/O failure
    \\
;

pub const DiagnosticsFormat = enum { text, json };
/// `raw` is `interface`'s record verbatim rather than its rendered form
/// (`dump/interface.zig`'s `writeRaw`): the pretty dump goes through the
/// type renderer, which re-sorts a record's fields by text, so it cannot
/// see a difference in the bytes `fast-compiler.md` §8.1 hashes.
/// It exists so a test can assert "the same at every `--jobs`" about the
/// record and not about a printer.
/// `ownership` was hidden until the checker it reports became `check`'s and
/// `build`'s on an in-place platform (`ownership-checker.md` §2.4, §28.3).
/// `typekeys` is hidden, as `--stage=ownership`'s flags are: the checker's
/// type keys (checker-v2.md §36), an artifact only the points-to analysis
/// reads, printed for the corpus.
pub const Stage = enum { tokens, ast, bir, interface, raw, types, graph, dispatch, writes, ownership, typekeys };

/// Options every subcommand accepts.
pub const Common = struct {
    diagnostics: DiagnosticsFormat = .text,
    self_profile: ?[]const u8 = null,
    /// null means "logical CPUs", decided by `main`.
    jobs: ?u32 = null,
    root: ?[]const u8 = null,
    /// `--core`: the files are the core package, where `foreign` is legal.
    core: bool = false,
    /// `--core-root=<dir>`: read core from there instead of the embedded
    /// copy (checker.md §2).
    core_root: ?[]const u8 = null,
    /// `--pattern-budget=<n>`: the work one `case` may spend on the
    /// usefulness analysis (checker.md §6.6). null means the default.
    ///
    /// It is a flag and not only a test knob because exhausting it is now an
    /// ERROR (`pattern_budget_exhausted`), and a diagnostic that says "this
    /// was too big to decide" has to leave the author a way to say "decide it
    /// anyway". The message names this flag, so the flag has to exist.
    pattern_budget: ?u32 = null,
    /// `--explain`: emit the informational diagnostics that are otherwise
    /// suppressed (static-dispatch-spike.md §10 preamble, A.10).
    ///
    /// The one diagnostic it first gated, `ambiguous_method_receiver`, has
    /// been emitted by default since 2026-09-18 (A.83). Since 2026-10-02 it
    /// gates `unit_discarded` (language.md §12.10), until the enforce step
    /// of `⊤` emits that by default; the `⊤` migration reads it.
    explain: bool = false,
    /// `--roundtrip-interfaces` — **hidden**, and hidden on purpose
    /// (`fast-compiler.md` §8's *The interface hash*).
    ///
    /// Every module's record is written to bytes and read back IN PLACE the
    /// moment its check finishes, so every dependent, every dump, every
    /// dispatch table and every emitted file downstream is built from a
    /// record that has been through `resolve/iface_bytes.zig`. A run with it
    /// must be byte-identical to one without, which is the acceptance test
    /// of the whole slice.
    ///
    /// It is absent from `usage` and from `checker.md` §2's table because it
    /// is diagnostic surface, not product surface. A test-only entry point
    /// was the alternative and is refused: the suite is black-box, and an
    /// in-source hook would move the assertion off the thing that ships.
    roundtrip_interfaces: bool = false,
    /// `--roundtrip-dispatch` — hidden, and `--roundtrip-interfaces`' twin
    /// for the cache entry's sidecar (`fast-compiler.md` §8).
    ///
    /// On `Common` rather than on `check` and `build`, exactly as its twin
    /// is, because every command that resolves runs the checker and the
    /// round-trip tests have to be able to pass it to `dump` as well.
    roundtrip_dispatch: bool = false,
    /// `--roundtrip-frontend` — hidden, and the third of that family
    /// (`fast-compiler.md` §8's *The front-end artifacts, and the file key*,
    /// `frontend.md` §1). The first that is not the checker's: every file's
    /// `Bir`, token spans, line-start table and front-end diagnostics are
    /// written to bytes and read back IN PLACE the moment its per-file phase
    /// ends and before anything downstream reads them.
    ///
    /// On `Common` like its two siblings, because `dump` has to be able to
    /// take it: `dump --stage=bir` is the lossless textual form of exactly
    /// these artifacts and is therefore the identity oracle the round trip is
    /// asserted against.
    roundtrip_frontend: bool = false,
    /// `--iface-hash` — hidden, for `--roundtrip-interfaces`' reasons.
    /// Makes `check` print one `<package>:<Module> <32 hex digits>` line per
    /// module, `core` and the platform included, sorted by that key.
    iface_hash: bool = false,
    /// `--ownership-everywhere` — **hidden**, test-only and temporary
    /// (`ownership-checker.md` §30.7, slice O0): run the ownership checker
    /// as if every platform edited lists in place. Every chain enforces, as
    /// one that says `"lists": "in-place"` does; every platform module is in
    /// place for §20.2's entry rows; and the name table also gives the
    /// direct row to `browser-tea`'s `Tea.*`, `browser`'s `Browser.program`
    /// and the test platform `page`'s `Page.sandbox`. It is §30.2's
    /// measurement patch, whole, so that the measurement is a script
    /// (`bench/ownership-everywhere.mjs`) and not a patch. The checked core
    /// is read as built, its blocks made under the ordinary rows, as the
    /// patch read it; a cache's entries go to its `ownership-everywhere/`
    /// subdirectory (`cache/Dir.zig`'s `into`).
    ///
    /// On `Common` for `--roundtrip-dispatch`'s reason: `check` and `build`
    /// enforce with it, and `dump --stage=ownership` must report under the
    /// same rows. Absent from `usage`, for `--allow-debug`'s reason. It is
    /// deleted when enforcement becomes the language's (§30.7, O4).
    ownership_everywhere: bool = false,
    /// `--ownership-records-lost` — **hidden** and test-only
    /// (`ownership-checker.md` §31.4 item 6): every record condition fails
    /// approximately, so that a test can show no list's verdict reads one —
    /// its list lines byte for byte those of the ordinary run. On `Common`
    /// for `--ownership-everywhere`'s reason; absent from `usage`.
    ownership_records_lost: bool = false,
    /// `--ownership=v1|v2` — **hidden** and test-only (`ownership-v2.md`
    /// §7.2, §8): which ownership checker `check`, `build` and `dump` run.
    /// `v1` is `src/own/`, frozen, and the default; `v2` is the checker
    /// `ownership-v2.md` specifies, which is not built yet, so a command
    /// given it says so and exits 2 (`main.zig`). On `Common` for
    /// `--ownership-everywhere`'s reason: the whole-corpus diff dumps every
    /// root under both. Absent from `usage`. Deleted with v1 (§8.3).
    /// `v3` is the step 0 prototype of research report 110 (`src/own3/`,
    /// research report 111): lists only, hidden and test-only as `v2` is.
    /// Null when no flag names one: v1, or the checker the platform names
    /// (`"ownership"`, `boundary.md` §5.2) for `check` and `build`.
    ownership: ?OwnershipChecker = null,
};

/// The ownership checkers (`Common.ownership`).
pub const OwnershipChecker = enum { v1, v2, v3 };

/// The persistent cache's flags (`frontend.md` §1, `fast-compiler.md` §8).
///
/// **They belong to `check` and `build` and to no other subcommand.** `fmt`
/// resolves nothing and `dump` prints a representation rather than a result,
/// so a cache flag on either would be accepted and do nothing — the mistake
/// `--source-maps` is refused to avoid. `fmt --cache-dir=x` is therefore the
/// ordinary `unknown option` and exit `2`, which falls out of the field
/// living here rather than on `Common`.
pub const Cache = struct {
    /// `--cache-dir=<path>`: keep checked modules between runs in this
    /// directory. **Null means `.beni-cache/` in the working directory**
    /// (`Dir.default_path`): the interface cutoff makes a cache worth
    /// having, and its harness established that it is right about every
    /// input, which was the condition for making it the default.
    ///
    /// The difference between null and a named path is what a FAILURE means: a
    /// named directory that cannot be created is exit 2 with the path, because
    /// a person who wrote the flag meant it; the default silently degrades to
    /// no cache, because a read-only working directory must not fail a build.
    dir: ?[]const u8 = null,
    /// `--no-cache`: read and write no cache at all. It existed BEFORE there
    /// was a default so that a script written then keeps working now, and it
    /// is what a test's oracle runs pass — a `--no-cache` run
    /// must stay cache-free or it is no oracle.
    off: bool = false,
    /// `--cache-build-id=<s>` — **hidden**, for `--roundtrip-interfaces`'
    /// reasons. Its bytes replace the compiler build id in the cache key
    /// (`src/build_id.zig`), which is how "a compiler change discards the
    /// whole cache" is written as a fixture rather than as a rebuild.
    build_id: ?[]const u8 = null,
    /// `--cache-keys` — hidden, and `check`'s alone. One
    /// `<package>:<Module> <32 hex digits>` line per module on stdout,
    /// sorted by that key, exactly as `--iface-hash` prints the record's.
    ///
    /// It is how an edit-scenario fixture asserts *which* modules a change
    /// reached, with no cache directory involved — which is why it lands
    /// before a byte is ever written to disk.
    keys: bool = false,
    /// `--frontend-keys` — hidden, `check`'s alone, and `--cache-keys`' twin
    /// (`frontend.md` §1). One `<path> <32 hex digits>` line per FILE
    /// on stdout, sorted by path.
    ///
    /// The two are printed side by side in the edit-scenario table because
    /// the DIVERGENCE between them is the whole reason the front-end cache exists: a body
    /// edit in a leaf moves one file key and three module keys, so the leaf
    /// re-lowers and its importers re-check without re-lowering. A key per
    /// file and not per module, because the front end is per file — a path
    /// that names no module still has one.
    frontend_keys: bool = false,
    /// `--dep-digest` — hidden, `check`'s alone, and `--iface-hash`'s twin
    /// (`checker.md` §7, *The dependency digest*). One
    /// `<package>:<Module> <32 hex digits>` line per module on stdout, `core`
    /// and the platform included, sorted by that key.
    ///
    /// The two are printed side by side in the edit-scenario table because
    /// they answer the two halves of "what can a dependent see?": the hash is
    /// what the module PUBLISHES and the digest is what its dependents READ.
    /// It lands before the key changes, for `--cache-keys`' reason — the whole
    /// invalidation table is fixtures against it, with no cache directory in
    /// sight.
    dep_digest: bool = false,
    /// `--cutoff-compare` — hidden, `check`'s alone. Compute the CUTOFF key
    /// beside the one the run uses, and print a second `--cache-keys` block
    /// for it (`fast-compiler.md` §8).
    ///
    /// It exists for ONE assertion, over two runs of an edited tree: **old key
    /// equal ⇒ new key equal.** The cutoff key is COARSER than the transitive
    /// one and may never be finer; a violation would mean it depends on
    /// something the old key did not, which is impossible unless a term is
    /// wrong — a determinism bug in the digest, and the only thing that could
    /// make the cutoff unsound toward a wrong answer. The other direction IS
    /// the cutoff, and what validates it is output identity.
    cutoff_compare: bool = false,
    /// `--type-keys` — hidden, `check`'s alone. Print every source module's
    /// type keys after the run, in path order, as `dump --stage=typekeys`
    /// does (checker-v2.md §36). `dump` reads no cache, and this is how a
    /// fixture asserts that a module installed from the cache has the keys a
    /// fresh check gives it.
    type_keys: bool = false,
};

pub const Check = struct {
    common: Common = .{},
    cache: Cache = .{},
    /// `--platform`: the same value `build` takes, resolved the same way
    /// (frontend.md §1, boundary.md §5.3). **Optional here**, because a
    /// library and a platform-free module must stay checkable; null is "no
    /// platform", which is what `check` ran with until 2026-09-18 and what
    /// made it useless on every program that imports its platform for
    /// `Program`.
    platform: ?[]const u8 = null,
    paths: []const []const u8,
};

pub const Build = struct {
    common: Common = .{},
    cache: Cache = .{},
    /// `--platform`: an embedded platform's name, or a directory holding a
    /// package whose manifest says `"platform": true` (boundary.md §2).
    platform: []const u8,
    out: []const u8 = default_out,
    /// `--library` (backend.md §2): no `main` is required, no entry file is
    /// written, and §9's reachability roots are every name the root
    /// package's modules export.
    ///
    /// **It was never in `--source-maps`' company**: that one was refused
    /// while it was not implemented (with `--release` until §11.2), and
    /// this one landed with §9 and did something the day it landed.
    library: bool = false,
    /// `--release` (backend.md §2, §9): local dead bindings out, short
    /// names, compact printing and joined `const` runs. It takes no value,
    /// composes with `--library`, `--out` and `--jobs`, and **implies
    /// nothing** but one thing — elimination is always on — and that is
    /// that it writes no source maps unless `--source-maps` asks for them
    /// (§11.2).
    release: bool = false,
    /// `--allow-debug` — **hidden**, and hidden for exactly
    /// `--roundtrip-interfaces`' reason: it is diagnostic surface, not
    /// product surface.
    ///
    /// It turns off one thing and nothing else — `backend.md` §9's refusal
    /// of a `--release` build that still reaches `core/Debug` — and it does
    /// not change a byte of what either build emits. It exists because
    /// `Debug.log` is the corpus's only instrument for observing evaluation
    /// order, and the `--release` second pass over all 121 `run/` fixtures
    /// is what proved the wide inliner unsafe (`backend.md` §9 item 1). A
    /// refusal with no way past it would blind that pass, which is the one
    /// guard a minifier's failure mode has.
    ///
    /// Absent from `usage`, and from `backend.md` §2's table, for the same
    /// reason: a user has no business reaching for it, and the alternative —
    /// a test-only entry point — would move the assertion off the thing
    /// that ships.
    allow_debug: bool = false,
    /// `--test-hooks` — **hidden**, for `--allow-debug`'s reason: test-only
    /// surface. `Js.testHooks ()` is `true`, so a platform's test hooks —
    /// the paths a corpus fixture drives a Durable Object's `tick` and
    /// `alarm` through (`boundary.md` §9.12 (k)) — are compiled in; without
    /// it they are dropped as a release build drops `Js.development`'s
    /// arm (`backend.md` §4), so a user's build never holds them.
    test_hooks: bool = false,
    /// `--sanitize-records` — **hidden**, for `--allow-debug`'s reason:
    /// the stale-read sanitiser for records written in place
    /// (`ownership-checker.md` §31.12 slice 3, `Lower.Input.sanitize_records`).
    /// Development builds only.
    sanitize_records: bool = false,
    /// `--sanitize-lists` — **hidden**, for `--allow-debug`'s reason: the
    /// stale-read sanitiser for lists (`ownership-v2.md` §7.3,
    /// `Lower.Input.sanitize_lists`): each accepted list write runs on a
    /// copy and poisons the list it wrote. Development builds only, and
    /// only a build that enforces ownership (`build/Command.zig`). It also
    /// traps an identity compare (`Js.same`) whose answer an in-place write
    /// would change (research report 140).
    sanitize_lists: bool = false,
    /// `--lists-in-place` — **hidden**, for `--allow-debug`'s reason: the
    /// in-place oracle (research report 140). Each list write the checker
    /// accepted edits its base's own array, so every holder of the list
    /// sees the write, as the target lowering's would (`backend.md` §4,
    /// *Every platform edits in place*). With `--release` too, so the release
    /// optimiser is inside the oracle (research report 141). Only a build
    /// that enforces ownership, and never with `--sanitize-lists`.
    lists_in_place: bool = false,
    /// `--records-in-place` — **hidden**, for `--allow-debug`'s reason:
    /// the build enforces the ownership check, as an in-place platform's
    /// does, and so writes the records of every module whose demands were
    /// all accepted in place (`ownership-checker.md` §30.7, *O4a*; R-8.5).
    /// It is the records differential's switch, which needs neither
    /// `--ownership-everywhere`'s other rows nor an in-place platform.
    /// Until record enforcement is apart from list enforcement (O4a), it
    /// enforces both.
    records_in_place: bool = false,
    /// `--schema-shapes=always|never` — **hidden**, for `--allow-debug`'s
    /// reason: every validator run with a shape takes it, or none does,
    /// whatever the program's count of them against
    /// `SchemaValid.shape_threshold` (`schema.md` §6, *How a program chooses
    /// between shapes and workers*). `zig build test-shape-threshold` builds
    /// a program both ways to check that T is still the crossover. Null: the
    /// count decides.
    schema_shapes: ?bool = null,
    /// `--fuzz` — **hidden**, for `--allow-debug`'s reason: a test-only
    /// build for differential fuzzing (`browser-direct.md` §8.3's contract),
    /// on every platform and with `--release`: every constructor is kept
    /// built, a program's message type keeps its development
    /// representation, and under a lowering that compiles programs whole
    /// each mount's dispatcher is reachable as
    /// `globalThis.__beniFuzz.send(program, msg)`.
    fuzz: bool = false,
    /// `--check-call-graph` — **hidden**, for `--allow-debug`'s reason: a test
    /// instrument (#685). Under `--release` every function body the
    /// specialiser's call graph left unreached throws when it runs, so the
    /// corpus's release passes fail on a body the graph missed.
    check_call_graph: bool = false,
    /// `--points-to-largest` — **hidden**, for `--allow-debug`'s reason: a
    /// measuring instrument (`plans/type-directed-points-to.md` slice 0).
    /// Under `--release` the specialiser's fact 3 remembers where each of its
    /// vars came from, and the build writes one line to stderr naming the
    /// var that held the most sites and where in the source its node is.
    /// It changes no emitted byte.
    points_to_largest: bool = false,
    /// `--rep-keys` — **hidden**, for `--allow-debug`'s reason: under
    /// `--release`, the build writes to stdout the table of representation
    /// keys it lowered with and, per module, the key of every name and node
    /// lowering keyed (`backend.md` §9, *Declared-type filtering of fact 3*;
    /// `js/RepKeys.zig`). What the corpus pins them by. It changes no
    /// emitted byte.
    rep_keys: bool = false,
    /// `--no-prerender` — **hidden**, for `--allow-debug`'s reason: a
    /// program whose `main` says `Browser.prerender` is built as if it did
    /// not — the call compiled as its program, no page written but the
    /// shell with no view (`prerender.md` §5.2). The corpus builds each
    /// prerendered project both ways and compares the pages' transcripts.
    no_prerender: bool = false,
    /// `--watch` (`frontend.md` §10.3): build, then rebuild on every change
    /// to the inputs until SIGINT.
    watch: bool = false,
    /// `--poll-interval=<ms>`: how often a watch looks at its inputs.
    /// Refused without `--watch`, since it would do nothing.
    poll_interval_ms: u32 = default_poll_interval_ms,
    /// The URL path `--out` is served under (`frontend.md` §10.1's
    /// `"base"`): what the page shell puts before the entry file's name.
    base: []const u8 = default_base,
    /// `backend.md` §11: a `.mjs.map` beside every emitted module. On by
    /// default in a development build, `--no-source-maps` turns it off;
    /// off by default with `release`, and `--source-maps` turns it on
    /// (§11.2).
    source_maps: bool = true,
    paths: []const []const u8,
};

pub const default_out = "out";
pub const default_poll_interval_ms: u32 = 200;
pub const default_base = "/";

/// `beni serve` (`frontend.md` §10.4): a `build --watch` and a static HTTP
/// server for its `--out`.
pub const Serve = struct {
    build: Build,
    port: u16 = default_port,
    host: []const u8 = default_host,
    /// `--no-reload` turns it off: the live-reload script injected into
    /// every HTML response.
    reload: bool = true,
};

pub const default_port: u16 = 8000;
pub const default_host = "127.0.0.1";

/// `beni new` (`frontend.md` §10.2).
pub const New = struct {
    template: Template = .@"browser-tea",
    dir: []const u8,
};

pub const Template = enum { @"browser-tea", node };

/// `beni skill` (frontend.md §12.3): print the installed skill folder's
/// path, or put the folder into a harness directory the user names.
pub const Skill = union(enum) {
    locate,
    install: SkillInstall,
};

pub const SkillInstall = struct {
    dir: []const u8,
    /// `--link`: a symlink to the installed folder instead of a copy.
    link: bool = false,
    /// `--force`: replace an existing `<dir>/beni`.
    force: bool = false,
};

/// A project's `"build"` defaults (`frontend.md` §10.1), read from its
/// `beni.json` by `main` before `parseWith`: what `build` and `serve` use for
/// `--platform`, the paths and `--out` when the command line gives none.
/// The command line wins, field by field.
pub const Defaults = struct {
    platform: ?[]const u8 = null,
    paths: ?[]const []const u8 = null,
    out: ?[]const u8 = null,
    /// `"build"."base"`: the URL path the output is served under.
    base: ?[]const u8 = null,
};

pub const Fmt = struct {
    common: Common = .{},
    check: bool = false,
    stdout: bool = false,
    /// `--migrate-cons`, hidden: rewrite `::` in the list syntax
    /// (`Format.migrateCons`) instead of formatting.
    migrate_cons: bool = false,
    /// `--migrate-names`, hidden: write `modBy`, `remainderBy` and
    /// `logBase` as `Int.mod`, `Int.rem` and `Float.log`
    /// (`Format.migrateNames`) instead of formatting.
    migrate_names: bool = false,
    /// `--migrate-let`, hidden: format, printing every `let … in` as the
    /// block it becomes (`Format.Options.migrate_let`).
    migrate_let: bool = false,
    /// `--migrate-trailing-lambda`, hidden: what plain `fmt` does, since
    /// the formatter writes trailing lambdas itself (frontend.md §11.5);
    /// kept so a branch written before can be migrated with the flag its
    /// mechanical commit names.
    migrate_trailing_lambda: bool = false,
    /// Convert accepted ASCII notation to Unicode while formatting.
    to_unicode: bool = false,
    to_ascii: bool = false,
    /// Drop redundant unit else branches and the unit discards named by `--discards`.
    migrate_top: bool = false,
    /// `--migrate-init`, hidden: write the `init = e` of every program
    /// record `init = λ⊤ → e` (`Format.migrateInit`, frontend.md §11.10).
    migrate_init: bool = false,
    /// `--discards=<file>`, hidden, with `--migrate-top`: the JSON array
    /// of a `check --explain --diagnostics=json` run.
    discards: ?[]const u8 = null,
    paths: []const []const u8,
};

pub const Dump = struct {
    common: Common = .{},
    stage: Stage,
    positions: bool = false,
    /// `--platform`, for the stages that resolve imports. `parseDump`
    /// refuses it on the others rather than accepting a flag that does
    /// nothing, which is the rule `--source-maps` set (backend.md §2).
    platform: ?[]const u8 = null,
    /// `--writes-work=<n>` — hidden, test-only: the write-set pass's work
    /// cap W (write-sets.md §6.1), lowered so a fixture can reach it.
    writes_work: ?u64 = null,
    /// `--msg-types` — hidden, test-only: with `--stage=writes`, print each
    /// program's message type for the page fuzzer instead of its write
    /// sets (browser-direct.md §8.3, amended 2026-10-09).
    msg_types: bool = false,
    /// `--ownership-totals` — hidden, like the stage: with
    /// `--stage=ownership`, print only the `total`, `cause` and `pending`
    /// lines, for scripts (`ownership-checker.md` §16.11).
    ownership_totals: bool = false,
    /// `--ownership-flips=<flip>|<flip>…` — hidden, test-only: with
    /// `--stage=ownership`, run the pass once as written and once per flip
    /// of an ownership word, and print whether each flip changes the report
    /// (`ownership-checker.md` §24.6). A flip is
    /// `Module.name:<slot>:<from>><to>[+…]`, `<slot>` a parameter from 1 or
    /// `res`, a word or `-`.
    /// `--ownership-skew-sites` — hidden, test-only: with
    /// `--stage=ownership`, forget what the module check observed of each
    /// target before the report is compared with it, so a test sees the
    /// dump refuse to print verdicts the check did not compute.
    ownership_skew_sites: bool = false,
    /// `--ownership-both` — hidden, test-only: with `--stage=ownership`,
    /// print v1's report, then the line `== ownership v2`, then v2's, from
    /// one check of the program (`ownership-v2.md` §7.2: the corpus
    /// harness's parity, one process per program).
    ownership_both: bool = false,
    ownership_flips: ?[]const u8 = null,
    /// `--ownership-below` — hidden, test-only: with `--stage=ownership
    /// --ownership=v2`, each summary's parameters' object slots written out
    /// (`ownership-v2.md` §2.9.1, *One spelling of a subtree*), so a
    /// script compares a deep occurrence with its written-out spelling.
    ownership_below: bool = false,
    /// `--ownership-short-candidates` — hidden, test-only: with
    /// `--stage=ownership --ownership=v2`, each recursive group skips its
    /// inference rounds and is validated from ⊥, so every candidate is short
    /// on purpose and §2.12's validation round must find each defect, join it
    /// and validate again (`ownership-v2.md` §2.12 step 3, §8 S4).
    ownership_short_candidates: bool = false,
    file: []const u8,
};

pub const Command = union(enum) {
    build: Build,
    check: Check,
    fmt: Fmt,
    dump: Dump,
    serve: Serve,
    new: New,
    skill: Skill,
    version,
    help,
};

/// A usage error's one-line message, without the trailing newline. Carried
/// by value so `parse` needs no allocator for the failure path.
pub const Usage = struct {
    buf: [256]u8 = undefined,
    len: usize = 0,

    pub fn message(u: *const Usage) []const u8 {
        return u.buf[0..u.len];
    }

    fn init(comptime fmt: []const u8, args: anytype) Usage {
        var u: Usage = .{};
        const written = std.fmt.bufPrint(&u.buf, fmt, args) catch &u.buf; // truncated is still a message
        u.len = written.len;
        return u;
    }
};

pub const Result = union(enum) {
    command: Command,
    usage: Usage,
};

/// Parse `args` (without the program name). Path lists are allocated from
/// `gpa`; option values are slices of `args`.
pub fn parse(gpa: Allocator, args: []const [:0]const u8) Allocator.Error!Result {
    return parseWith(gpa, args, .{});
}

/// Whether `args` is a command that takes a project's `"build"` defaults
/// (`frontend.md` §10.1): `build` or `serve`. `main` reads `beni.json` for
/// these and for nothing else.
pub fn wantsProject(args: []const [:0]const u8) bool {
    if (args.len == 0) return false;
    return std.mem.eql(u8, args[0], "build") or std.mem.eql(u8, args[0], "serve");
}

/// The `--root=<dir>` among `args`, before any `--`: where `main` looks for
/// the project's `beni.json`, the directory `Session` reads it from.
pub fn rootArg(args: []const [:0]const u8) ?[]const u8 {
    for (args) |arg| {
        if (std.mem.eql(u8, arg, "--")) return null;
        if (std.mem.startsWith(u8, arg, "--root=") and arg.len > "--root=".len) return arg["--root=".len..];
    }
    return null;
}

/// `parse`, with the project's `"build"` defaults for `build` and `serve`.
/// Still pure: `main` read the manifest.
pub fn parseWith(gpa: Allocator, args: []const [:0]const u8, defaults: Defaults) Allocator.Error!Result {
    if (args.len == 0) return .{ .usage = .init("beni: missing subcommand; run 'beni help' for usage", .{}) };
    const sub = args[0];
    const rest = args[1..];

    if (std.mem.eql(u8, sub, "version")) {
        if (rest.len != 0) return .{ .usage = .init("beni: version takes no arguments", .{}) };
        return .{ .command = .version };
    }
    if (std.mem.eql(u8, sub, "help") or std.mem.eql(u8, sub, "--help") or std.mem.eql(u8, sub, "-h")) {
        if (rest.len != 0) return .{ .usage = .init("beni: help takes no arguments", .{}) };
        return .{ .command = .help };
    }
    if (std.mem.eql(u8, sub, "build")) return parseBuild(gpa, rest, defaults);
    if (std.mem.eql(u8, sub, "serve")) return parseServe(gpa, rest, defaults);
    if (std.mem.eql(u8, sub, "new")) return parseNew(gpa, rest);
    if (std.mem.eql(u8, sub, "skill")) return parseSkill(rest);
    if (std.mem.eql(u8, sub, "check")) return parseCheck(gpa, rest);
    if (std.mem.eql(u8, sub, "fmt")) return parseFmt(gpa, rest);
    if (std.mem.eql(u8, sub, "dump")) return parseDump(gpa, rest);
    return .{ .usage = .init("beni: unknown subcommand '{s}'; run 'beni help' for usage", .{sub}) };
}

/// One pass over the arguments after the subcommand. Flags known to every
/// command are applied to `common`; command-specific flags are matched by
/// `Specific`; everything else is a positional (after `--`, everything is).
fn Scanner(comptime Specific: type) type {
    return struct {
        common: Common = .{},
        specific: Specific = .{},
        positionals: std.ArrayList([]const u8) = .empty,

        const Self = @This();

        fn scan(self: *Self, gpa: Allocator, args: []const [:0]const u8) Allocator.Error!?Usage {
            var only_positionals = false;
            for (args) |arg| {
                if (only_positionals or arg.len < 2 or arg[0] != '-') {
                    try self.positionals.append(gpa, arg);
                    continue;
                }
                if (std.mem.eql(u8, arg, "--")) {
                    only_positionals = true;
                    continue;
                }
                const eq = std.mem.indexOfScalar(u8, arg, '=');
                const name = if (eq) |i| arg[0..i] else arg;
                const value: ?[]const u8 = if (eq) |i| arg[i + 1 ..] else null;
                if (try self.specific.apply(name, value)) |u| return u;
                if (self.specific.consumed) {
                    self.specific.consumed = false;
                    continue;
                }
                if (try applyCommon(&self.common, name, value)) |u| return u;
            }
            return null;
        }
    };
}

/// Returns a usage error, or null when `name` was handled or is not common.
fn applyCommon(common: *Common, name: []const u8, value: ?[]const u8) Allocator.Error!?Usage {
    if (std.mem.eql(u8, name, "--diagnostics")) {
        const v = value orelse return needsValue(name, "text|json");
        common.diagnostics = std.meta.stringToEnum(DiagnosticsFormat, v) orelse
            return Usage.init("beni: invalid value '{s}' for --diagnostics (expected text or json)", .{v});
        return null;
    }
    if (std.mem.eql(u8, name, "--self-profile")) {
        const v = value orelse return needsValue(name, "<path>");
        if (v.len == 0) return needsValue(name, "<path>");
        common.self_profile = v;
        return null;
    }
    if (std.mem.eql(u8, name, "--jobs")) {
        const v = value orelse return needsValue(name, "<n>");
        const n = std.fmt.parseInt(u32, v, 10) catch 0;
        if (n == 0) return Usage.init("beni: invalid value '{s}' for --jobs (expected a positive integer)", .{v});
        common.jobs = n;
        return null;
    }
    if (std.mem.eql(u8, name, "--pattern-budget")) {
        const v = value orelse return needsValue(name, "<n>");
        const n = std.fmt.parseInt(u32, v, 10) catch 0;
        if (n == 0) return Usage.init("beni: invalid value '{s}' for --pattern-budget (expected a positive integer)", .{v});
        common.pattern_budget = n;
        return null;
    }
    if (std.mem.eql(u8, name, "--root")) {
        const v = value orelse return needsValue(name, "<dir>");
        if (v.len == 0) return needsValue(name, "<dir>");
        common.root = v;
        return null;
    }
    if (std.mem.eql(u8, name, "--core")) {
        if (value != null) return noValue(name);
        common.core = true;
        return null;
    }
    if (std.mem.eql(u8, name, "--explain")) {
        if (value != null) return noValue(name);
        common.explain = true;
        return null;
    }
    // The two hidden flags of `fast-compiler.md` §8. Accepted like `--jobs`,
    // absent from `usage` — see `Common.roundtrip_interfaces`.
    if (std.mem.eql(u8, name, "--roundtrip-interfaces")) {
        if (value != null) return noValue(name);
        common.roundtrip_interfaces = true;
        return null;
    }
    if (std.mem.eql(u8, name, "--roundtrip-dispatch")) {
        if (value != null) return noValue(name);
        common.roundtrip_dispatch = true;
        return null;
    }
    if (std.mem.eql(u8, name, "--roundtrip-frontend")) {
        if (value != null) return noValue(name);
        common.roundtrip_frontend = true;
        return null;
    }
    if (std.mem.eql(u8, name, "--iface-hash")) {
        if (value != null) return noValue(name);
        common.iface_hash = true;
        return null;
    }
    // Hidden and test-only (see `Common.ownership_everywhere`).
    if (std.mem.eql(u8, name, "--ownership-everywhere")) {
        if (value != null) return noValue(name);
        common.ownership_everywhere = true;
        return null;
    }
    // Hidden and test-only (see `Common.ownership_records_lost`).
    if (std.mem.eql(u8, name, "--ownership-records-lost")) {
        if (value != null) return noValue(name);
        common.ownership_records_lost = true;
        return null;
    }
    // Hidden and test-only (see `Common.ownership`).
    if (std.mem.eql(u8, name, "--ownership")) {
        const v = value orelse return needsValue(name, "v1|v2|v3");
        common.ownership = std.meta.stringToEnum(OwnershipChecker, v) orelse return needsValue(name, "v1|v2|v3");
        return null;
    }
    if (std.mem.eql(u8, name, "--core-root")) {
        const v = value orelse return needsValue(name, "<dir>");
        if (v.len == 0) return needsValue(name, "<dir>");
        common.core_root = v;
        return null;
    }
    return Usage.init("beni: unknown option '{s}'; run 'beni help' for usage", .{name});
}

fn needsValue(name: []const u8, what: []const u8) Usage {
    return Usage.init("beni: option '{s}' needs a value: {s}={s}", .{ name, name, what });
}

fn noValue(name: []const u8) Usage {
    return Usage.init("beni: option '{s}' does not take a value", .{name});
}

/// `--platform=<name>`, which `build`, `check` and `dump` all take
/// (frontend.md §1). One spelling, one message, one value: the three
/// commands must not drift apart about what the flag is, because a `check`
/// that resolves a platform differently from the `build` behind it is worse
/// than no `check`.
fn applyPlatform(slot: *?[]const u8, consumed: *bool, value: ?[]const u8) ?Usage {
    const v = value orelse return needsValue("--platform", "<name>");
    if (v.len == 0) return needsValue("--platform", "<name>");
    slot.* = v;
    consumed.* = true;
    return null;
}

/// The cache flags of `Cache`, which `check` and `build` share and no other
/// subcommand accepts. One spelling and one message for both, for
/// `applyPlatform`'s reason: a `check` that keyed its cache differently from
/// the `build` behind it would serve one of them a stale answer.
fn applyCache(cache: *Cache, consumed: *bool, name: []const u8, value: ?[]const u8) ?Usage {
    if (std.mem.eql(u8, name, "--cache-dir")) {
        const v = value orelse return needsValue(name, "<path>");
        if (v.len == 0) return needsValue(name, "<path>");
        cache.dir = v;
        consumed.* = true;
        return null;
    }
    if (std.mem.eql(u8, name, "--no-cache")) {
        if (value != null) return noValue(name);
        cache.off = true;
        consumed.* = true;
        return null;
    }
    if (std.mem.eql(u8, name, "--cache-build-id")) {
        const v = value orelse return needsValue(name, "<s>");
        if (v.len == 0) return needsValue(name, "<s>");
        cache.build_id = v;
        consumed.* = true;
    }
    return null;
}

const CheckSpecific = struct {
    consumed: bool = false,
    platform: ?[]const u8 = null,
    cache: Cache = .{},

    fn apply(self: *CheckSpecific, name: []const u8, value: ?[]const u8) Allocator.Error!?Usage {
        if (std.mem.eql(u8, name, "--platform")) {
            if (applyPlatform(&self.platform, &self.consumed, value)) |u| return u;
            return null;
        }
        // `check`'s alone: a `build` that printed keys on stdout would put
        // them where `frontend.md` §1 gives the product, and a build's
        // product is the files it wrote.
        if (std.mem.eql(u8, name, "--cache-keys")) {
            if (value != null) return noValue(name);
            self.cache.keys = true;
            self.consumed = true;
            return null;
        }
        if (std.mem.eql(u8, name, "--frontend-keys")) {
            if (value != null) return noValue(name);
            self.cache.frontend_keys = true;
            self.consumed = true;
            return null;
        }
        if (std.mem.eql(u8, name, "--dep-digest")) {
            if (value != null) return noValue(name);
            self.cache.dep_digest = true;
            self.consumed = true;
            return null;
        }
        if (std.mem.eql(u8, name, "--cutoff-compare")) {
            if (value != null) return noValue(name);
            self.cache.cutoff_compare = true;
            self.consumed = true;
            return null;
        }
        if (std.mem.eql(u8, name, "--type-keys")) {
            if (value != null) return noValue(name);
            self.cache.type_keys = true;
            self.consumed = true;
            return null;
        }
        if (applyCache(&self.cache, &self.consumed, name, value)) |u| return u;
        return null;
    }
};

fn parseCheck(gpa: Allocator, args: []const [:0]const u8) Allocator.Error!Result {
    var s: Scanner(CheckSpecific) = .{};
    errdefer s.positionals.deinit(gpa);
    if (try s.scan(gpa, args)) |u| {
        s.positionals.deinit(gpa);
        return .{ .usage = u };
    }
    if (s.positionals.items.len == 0) {
        s.positionals.deinit(gpa);
        return .{ .usage = .init("beni: check needs at least one path", .{}) };
    }
    // No "check needs --platform": a library, a single module and anything
    // that imports only core must stay checkable with no flag (frontend.md
    // §1). The cost of leaving it off is an `unknown_module` that names the
    // flag.
    return .{ .command = .{ .check = .{
        .common = s.common,
        .cache = s.specific.cache,
        .platform = s.specific.platform,
        .paths = try s.positionals.toOwnedSlice(gpa),
    } } };
}

const BuildSpecific = struct {
    consumed: bool = false,
    platform: ?[]const u8 = null,
    out: ?[]const u8 = null,
    /// `--source-maps` (true) or `--no-source-maps` (false); null takes
    /// the default, on in development and off under `--release`.
    source_maps: ?bool = null,
    /// Both of them were given.
    contradicts: bool = false,
    release: bool = false,
    library: bool = false,
    allow_debug: bool = false,
    test_hooks: bool = false,
    sanitize_records: bool = false,
    sanitize_lists: bool = false,
    lists_in_place: bool = false,
    records_in_place: bool = false,
    schema_shapes: ?bool = null,
    fuzz: bool = false,
    check_call_graph: bool = false,
    points_to_largest: bool = false,
    rep_keys: bool = false,
    no_prerender: bool = false,
    watch: bool = false,
    poll_interval_ms: ?u32 = null,
    cache: Cache = .{},

    fn apply(self: *BuildSpecific, name: []const u8, value: ?[]const u8) Allocator.Error!?Usage {
        if (applyCache(&self.cache, &self.consumed, name, value)) |u| return u;
        if (self.consumed) return null;
        if (std.mem.eql(u8, name, "--platform")) {
            if (applyPlatform(&self.platform, &self.consumed, value)) |u| return u;
        } else if (std.mem.eql(u8, name, "--out")) {
            const v = value orelse return needsValue(name, "<dir>");
            if (v.len == 0) return needsValue(name, "<dir>");
            self.out = v;
            self.consumed = true;
        } else if (std.mem.eql(u8, name, "--source-maps") or std.mem.eql(u8, name, "--no-source-maps")) {
            if (value != null) return noValue(name);
            const on = name[2] == 's';
            if (self.source_maps) |was| self.contradicts = self.contradicts or was != on;
            self.source_maps = on;
            self.consumed = true;
        } else if (std.mem.eql(u8, name, "--release")) {
            if (value != null) return noValue(name);
            self.release = true;
            self.consumed = true;
        } else if (std.mem.eql(u8, name, "--library")) {
            if (value != null) return noValue(name);
            self.library = true;
            self.consumed = true;
        } else if (std.mem.eql(u8, name, "--allow-debug")) {
            // The third hidden flag (see `Build.allow_debug`). Accepted like
            // `--library`, absent from `usage`.
            if (value != null) return noValue(name);
            self.allow_debug = true;
            self.consumed = true;
        } else if (std.mem.eql(u8, name, "--test-hooks")) {
            // A hidden flag (see `Build.test_hooks`), accepted like
            // `--allow-debug`.
            if (value != null) return noValue(name);
            self.test_hooks = true;
            self.consumed = true;
        } else if (std.mem.eql(u8, name, "--sanitize-records")) {
            // A hidden flag (see `Build.sanitize_records`).
            if (value != null) return noValue(name);
            self.sanitize_records = true;
            self.consumed = true;
        } else if (std.mem.eql(u8, name, "--sanitize-lists")) {
            // A hidden flag (see `Build.sanitize_lists`).
            if (value != null) return noValue(name);
            self.sanitize_lists = true;
            self.consumed = true;
        } else if (std.mem.eql(u8, name, "--lists-in-place")) {
            // A hidden flag (see `Build.lists_in_place`).
            if (value != null) return noValue(name);
            self.lists_in_place = true;
            self.consumed = true;
        } else if (std.mem.eql(u8, name, "--records-in-place")) {
            // A hidden flag (see `Build.records_in_place`).
            if (value != null) return noValue(name);
            self.records_in_place = true;
            self.consumed = true;
        } else if (std.mem.eql(u8, name, "--schema-shapes")) {
            // A hidden flag (see `Build.schema_shapes`).
            const v = value orelse return needsValue(name, "always|never");
            if (std.mem.eql(u8, v, "always")) {
                self.schema_shapes = true;
            } else if (std.mem.eql(u8, v, "never")) {
                self.schema_shapes = false;
            } else return needsValue(name, "always|never");
            self.consumed = true;
        } else if (std.mem.eql(u8, name, "--fuzz")) {
            // The fifth hidden flag (see `Build.fuzz`).
            if (value != null) return noValue(name);
            self.fuzz = true;
            self.consumed = true;
        } else if (std.mem.eql(u8, name, "--check-call-graph")) {
            // A hidden flag (see `Build.check_call_graph`).
            if (value != null) return noValue(name);
            self.check_call_graph = true;
            self.consumed = true;
        } else if (std.mem.eql(u8, name, "--no-prerender")) {
            // A hidden flag (see `Build.no_prerender`).
            if (value != null) return noValue(name);
            self.no_prerender = true;
            self.consumed = true;
        } else if (std.mem.eql(u8, name, "--points-to-largest")) {
            // A hidden flag (see `Build.points_to_largest`).
            if (value != null) return noValue(name);
            self.points_to_largest = true;
            self.consumed = true;
        } else if (std.mem.eql(u8, name, "--rep-keys")) {
            // A hidden flag (see `Build.rep_keys`).
            if (value != null) return noValue(name);
            self.rep_keys = true;
            self.consumed = true;
        } else if (std.mem.eql(u8, name, "--watch")) {
            if (value != null) return noValue(name);
            self.watch = true;
            self.consumed = true;
        } else if (std.mem.eql(u8, name, "--poll-interval")) {
            const v = value orelse return needsValue(name, "<ms>");
            const n = std.fmt.parseInt(u32, v, 10) catch 0;
            if (n == 0) return Usage.init("beni: invalid value '{s}' for --poll-interval (expected a positive number of milliseconds)", .{v});
            self.poll_interval_ms = n;
            self.consumed = true;
        }
        return null;
    }
};

fn parseBuild(gpa: Allocator, args: []const [:0]const u8, defaults: Defaults) Allocator.Error!Result {
    var s: Scanner(BuildSpecific) = .{};
    defer s.positionals.deinit(gpa);
    if (try s.scan(gpa, args)) |u| return .{ .usage = u };
    // `--poll-interval` without `--watch` would do nothing (`frontend.md`
    // §10.3), which is `--source-maps`' rule.
    if (s.specific.poll_interval_ms != null and !s.specific.watch) {
        return .{ .usage = .init("beni: --poll-interval needs --watch", .{}) };
    }
    return finishBuild(gpa, &s, defaults, "build");
}

/// What `build` and `serve` share once their flags are scanned: the
/// `--source-maps` contradiction, then the project's defaults under the command
/// line's values (`frontend.md` §10.1), then the two requirements.
fn finishBuild(gpa: Allocator, s: *Scanner(BuildSpecific), defaults: Defaults, command: []const u8) Allocator.Error!Result {
    // Source maps are a development build's default and a `--release`
    // build's choice (backend.md §2, §11.2).
    if (s.specific.contradicts) {
        return .{ .usage = .init("beni: --source-maps and --no-source-maps contradict each other", .{}) };
    }
    if (s.specific.sanitize_records and s.specific.release) {
        return .{ .usage = .init("beni: --sanitize-records is for development builds, not --release", .{}) };
    }
    if (s.specific.sanitize_lists and s.specific.release) {
        return .{ .usage = .init("beni: --sanitize-lists is for development builds, not --release", .{}) };
    }
    if (s.specific.lists_in_place and s.specific.sanitize_lists) {
        return .{ .usage = .init("beni: --lists-in-place and --sanitize-lists are two oracles; give one", .{}) };
    }
    const platform = s.specific.platform orelse defaults.platform orelse
        return .{ .usage = .init("beni: {s} needs --platform=<name>", .{command}) };
    if (defaults.base) |base| if (!validBase(base)) {
        return .{ .usage = .init("beni: beni.json's \"build\" \"base\" must be a URL path ending in '/', not '{s}'", .{base}) };
    };
    const default_paths = defaults.paths orelse &.{};
    if (s.positionals.items.len == 0 and default_paths.len == 0) {
        return .{ .usage = .init("beni: {s} needs at least one path", .{command}) };
    }
    const paths = if (s.positionals.items.len != 0)
        try s.positionals.toOwnedSlice(gpa)
    else
        try gpa.dupe([]const u8, default_paths);
    return .{ .command = .{ .build = .{
        .common = s.common,
        .cache = s.specific.cache,
        .platform = platform,
        .out = s.specific.out orelse defaults.out orelse default_out,
        .base = defaults.base orelse default_base,
        .library = s.specific.library,
        .release = s.specific.release,
        .allow_debug = s.specific.allow_debug,
        .test_hooks = s.specific.test_hooks,
        .sanitize_records = s.specific.sanitize_records,
        .sanitize_lists = s.specific.sanitize_lists,
        .lists_in_place = s.specific.lists_in_place,
        .records_in_place = s.specific.records_in_place,
        .schema_shapes = s.specific.schema_shapes,
        .fuzz = s.specific.fuzz,
        .points_to_largest = s.specific.points_to_largest,
        .check_call_graph = s.specific.check_call_graph,
        .rep_keys = s.specific.rep_keys,
        .no_prerender = s.specific.no_prerender,
        .source_maps = s.specific.source_maps orelse !s.specific.release,
        .watch = s.specific.watch,
        .poll_interval_ms = s.specific.poll_interval_ms orelse default_poll_interval_ms,
        .paths = paths,
    } } };
}

/// Whether `base` can stand before the entry file's name in the page shell
/// (`frontend.md` §10.1): it ends in `/` — `/app` would make `/app_main.mjs`,
/// a page that loads nothing — and holds nothing that could end the
/// attribute it is written into.
pub fn validBase(base: []const u8) bool {
    if (base.len == 0 or base[base.len - 1] != '/') return false;
    for (base) |c| {
        if (c <= ' ' or c == 0x7f or c == '"' or c == '\'' or c == '<' or c == '>' or c == '`') return false;
    }
    return true;
}

/// `serve`'s flags beside `build`'s (`frontend.md` §10.4).
const ServeSpecific = struct {
    consumed: bool = false,
    build: BuildSpecific = .{},
    port: ?u16 = null,
    host: ?[]const u8 = null,
    no_reload: bool = false,

    fn apply(self: *ServeSpecific, name: []const u8, value: ?[]const u8) Allocator.Error!?Usage {
        if (std.mem.eql(u8, name, "--port")) {
            const v = value orelse return needsValue(name, "<n>");
            self.port = std.fmt.parseInt(u16, v, 10) catch
                return Usage.init("beni: invalid value '{s}' for --port (expected 0 to 65535)", .{v});
            self.consumed = true;
            return null;
        }
        if (std.mem.eql(u8, name, "--host")) {
            const v = value orelse return needsValue(name, "<address>");
            if (v.len == 0) return needsValue(name, "<address>");
            self.host = v;
            self.consumed = true;
            return null;
        }
        if (std.mem.eql(u8, name, "--no-reload")) {
            if (value != null) return noValue(name);
            self.no_reload = true;
            self.consumed = true;
            return null;
        }
        if (try self.build.apply(name, value)) |u| return u;
        self.consumed = self.build.consumed;
        self.build.consumed = false;
        return null;
    }
};

fn parseServe(gpa: Allocator, args: []const [:0]const u8, defaults: Defaults) Allocator.Error!Result {
    var s: Scanner(ServeSpecific) = .{};
    defer s.positionals.deinit(gpa);
    if (try s.scan(gpa, args)) |u| return .{ .usage = u };
    // The build half, through the one path `build` takes, with `--watch`
    // implied.
    var b: Scanner(BuildSpecific) = .{ .common = s.common, .specific = s.specific.build, .positionals = s.positionals };
    s.positionals = .empty;
    defer b.positionals.deinit(gpa);
    b.specific.watch = true;
    const result = try finishBuild(gpa, &b, defaults, "serve");
    const build = switch (result) {
        .usage => return result,
        .command => |c| c.build,
    };
    return .{ .command = .{ .serve = .{
        .build = build,
        .port = s.specific.port orelse default_port,
        .host = s.specific.host orelse default_host,
        .reload = !s.specific.no_reload,
    } } };
}

const NewSpecific = struct {
    consumed: bool = false,
    template: ?Template = null,

    fn apply(self: *NewSpecific, name: []const u8, value: ?[]const u8) Allocator.Error!?Usage {
        if (std.mem.eql(u8, name, "--platform")) {
            const v = value orelse return needsValue(name, "<name>");
            self.template = std.meta.stringToEnum(Template, v) orelse
                return Usage.init("beni: new has templates for browser-tea and node, not '{s}'", .{v});
            self.consumed = true;
        }
        return null;
    }
};

fn parseNew(gpa: Allocator, args: []const [:0]const u8) Allocator.Error!Result {
    var s: Scanner(NewSpecific) = .{};
    defer s.positionals.deinit(gpa);
    if (try s.scan(gpa, args)) |u| return .{ .usage = u };
    if (s.positionals.items.len != 1) return .{ .usage = .init("beni: new needs exactly one directory", .{}) };
    return .{ .command = .{ .new = .{
        .template = s.specific.template orelse .@"browser-tea",
        .dir = s.positionals.items[0],
    } } };
}

/// `skill`, and `skill install [--link] [--force] <dir>` (frontend.md
/// §12.3). It takes none of the common options, because none of them means
/// anything to it, so each is the ordinary unknown option. No allocation:
/// at most two positionals matter, and the third is already an error.
fn parseSkill(args: []const [:0]const u8) Result {
    var link = false;
    var force = false;
    var positionals: [2][]const u8 = undefined;
    var count: usize = 0;
    var only_positionals = false;
    for (args) |arg| {
        if (!only_positionals and arg.len >= 2 and arg[0] == '-') {
            if (std.mem.eql(u8, arg, "--")) {
                only_positionals = true;
                continue;
            }
            const eq = std.mem.indexOfScalar(u8, arg, '=');
            const name = if (eq) |i| arg[0..i] else arg;
            if (std.mem.eql(u8, name, "--link")) {
                if (eq != null) return .{ .usage = noValue(name) };
                link = true;
            } else if (std.mem.eql(u8, name, "--force")) {
                if (eq != null) return .{ .usage = noValue(name) };
                force = true;
            } else {
                return .{ .usage = .init("beni: unknown option '{s}'; run 'beni help' for usage", .{name}) };
            }
            continue;
        }
        if (count < positionals.len) positionals[count] = arg;
        count += 1;
    }
    if (count == 0) {
        if (link) return .{ .usage = .init("beni: --link needs skill install", .{}) };
        if (force) return .{ .usage = .init("beni: --force needs skill install", .{}) };
        return .{ .command = .{ .skill = .locate } };
    }
    if (!std.mem.eql(u8, positionals[0], "install")) {
        return .{ .usage = .init("beni: skill has one subcommand, install, not '{s}'", .{positionals[0]}) };
    }
    if (count != 2) return .{ .usage = .init("beni: skill install needs exactly one directory", .{}) };
    return .{ .command = .{ .skill = .{ .install = .{ .dir = positionals[1], .link = link, .force = force } } } };
}

const FmtSpecific = struct {
    consumed: bool = false,
    check: bool = false,
    stdout: bool = false,
    migrate_cons: bool = false,
    migrate_names: bool = false,
    migrate_let: bool = false,
    migrate_trailing_lambda: bool = false,
    to_unicode: bool = false,
    to_ascii: bool = false,
    migrate_top: bool = false,
    migrate_init: bool = false,
    discards: ?[]const u8 = null,

    fn apply(self: *FmtSpecific, name: []const u8, value: ?[]const u8) Allocator.Error!?Usage {
        if (std.mem.eql(u8, name, "--migrate-init")) {
            if (value != null) return noValue(name);
            self.migrate_init = true;
            self.consumed = true;
        } else if (std.mem.eql(u8, name, "--migrate-top")) {
            if (value != null) return noValue(name);
            self.migrate_top = true;
            self.consumed = true;
        } else if (std.mem.eql(u8, name, "--discards")) {
            self.discards = value orelse return needsValue(name, "<file>");
            self.consumed = true;
        } else if (std.mem.eql(u8, name, "--to-ascii")) {
            if (value != null) return noValue(name);
            self.to_ascii = true;
            self.consumed = true;
        } else if (std.mem.eql(u8, name, "--to-unicode")) {
            if (value != null) return noValue(name);
            self.to_unicode = true;
            self.consumed = true;
        } else if (std.mem.eql(u8, name, "--migrate-trailing-lambda")) {
            if (value != null) return noValue(name);
            self.migrate_trailing_lambda = true;
            self.consumed = true;
        } else if (std.mem.eql(u8, name, "--migrate-names")) {
            if (value != null) return noValue(name);
            self.migrate_names = true;
            self.consumed = true;
        } else if (std.mem.eql(u8, name, "--migrate-let")) {
            if (value != null) return noValue(name);
            self.migrate_let = true;
            self.consumed = true;
        } else if (std.mem.eql(u8, name, "--migrate-cons")) {
            if (value != null) return noValue(name);
            self.migrate_cons = true;
            self.consumed = true;
        } else if (std.mem.eql(u8, name, "--check")) {
            if (value != null) return noValue(name);
            self.check = true;
            self.consumed = true;
        } else if (std.mem.eql(u8, name, "--stdout")) {
            if (value != null) return noValue(name);
            self.stdout = true;
            self.consumed = true;
        }
        return null;
    }
};

fn parseFmt(gpa: Allocator, args: []const [:0]const u8) Allocator.Error!Result {
    var s: Scanner(FmtSpecific) = .{};
    errdefer s.positionals.deinit(gpa);
    if (try s.scan(gpa, args)) |u| {
        s.positionals.deinit(gpa);
        return .{ .usage = u };
    }
    if (s.positionals.items.len == 0) {
        s.positionals.deinit(gpa);
        return .{ .usage = .init("beni: fmt needs at least one path", .{}) };
    }
    if (s.specific.check and s.specific.stdout) {
        s.positionals.deinit(gpa);
        return .{ .usage = .init("beni: fmt --check and --stdout are mutually exclusive", .{}) };
    }
    const migrations = @as(u8, @intFromBool(s.specific.migrate_cons)) +
        @intFromBool(s.specific.migrate_names) +
        @intFromBool(s.specific.migrate_let) +
        @intFromBool(s.specific.migrate_trailing_lambda) +
        @intFromBool(s.specific.to_unicode) +
        @intFromBool(s.specific.to_ascii) +
        @intFromBool(s.specific.migrate_top) +
        @intFromBool(s.specific.migrate_init);
    if (migrations > 1) {
        s.positionals.deinit(gpa);
        return .{ .usage = .init("beni: fmt's conversion and migration flags are mutually exclusive", .{}) };
    }
    if (s.specific.discards != null and !s.specific.migrate_top) {
        s.positionals.deinit(gpa);
        return .{ .usage = .init("beni: fmt --discards needs --migrate-top", .{}) };
    }
    return .{ .command = .{ .fmt = .{
        .common = s.common,
        .check = s.specific.check,
        .stdout = s.specific.stdout,
        .migrate_cons = s.specific.migrate_cons,
        .migrate_names = s.specific.migrate_names,
        .migrate_let = s.specific.migrate_let,
        .migrate_trailing_lambda = s.specific.migrate_trailing_lambda,
        .to_unicode = s.specific.to_unicode,
        .to_ascii = s.specific.to_ascii,
        .migrate_top = s.specific.migrate_top,
        .migrate_init = s.specific.migrate_init,
        .discards = s.specific.discards,
        .paths = try s.positionals.toOwnedSlice(gpa),
    } } };
}

const DumpSpecific = struct {
    consumed: bool = false,
    stage: ?Stage = null,
    positions: bool = false,
    platform: ?[]const u8 = null,
    writes_work: ?u64 = null,
    msg_types: bool = false,
    ownership_totals: bool = false,
    ownership_both: bool = false,
    ownership_skew_sites: bool = false,
    ownership_flips: ?[]const u8 = null,
    ownership_below: bool = false,
    ownership_short_candidates: bool = false,

    fn apply(self: *DumpSpecific, name: []const u8, value: ?[]const u8) Allocator.Error!?Usage {
        if (std.mem.eql(u8, name, "--platform")) {
            if (applyPlatform(&self.platform, &self.consumed, value)) |u| return u;
        } else if (std.mem.eql(u8, name, "--stage")) {
            const v = value orelse return needsValue(name, "tokens|ast|bir|interface|raw|types|graph|dispatch|writes|ownership");
            self.stage = std.meta.stringToEnum(Stage, v) orelse
                return Usage.init("beni: invalid value '{s}' for --stage (expected tokens, ast, bir, interface, raw, types, graph, dispatch or writes)", .{v});
            self.consumed = true;
        } else if (std.mem.eql(u8, name, "--positions")) {
            if (value != null) return noValue(name);
            self.positions = true;
            self.consumed = true;
        } else if (std.mem.eql(u8, name, "--writes-work")) {
            // Hidden and test-only (write-sets.md §6.1, N6): lowers the
            // write-set pass's work cap W so a fixture can reach it under
            // the test budget, as `--allow-debug` lets the release corpus
            // keep its instrument. Absent from `usage` on purpose.
            const v = value orelse return needsValue(name, "<n>");
            self.writes_work = std.fmt.parseUnsigned(u64, v, 10) catch
                return Usage.init("beni: invalid value '{s}' for --writes-work (expected a positive integer)", .{v});
            if (self.writes_work.? == 0) return Usage.init("beni: invalid value '{s}' for --writes-work (expected a positive integer)", .{v});
            self.consumed = true;
        } else if (std.mem.eql(u8, name, "--msg-types")) {
            // Hidden and test-only (browser-direct.md §8.3): the message
            // types the page fuzzer generates values of. Absent from
            // `usage` on purpose, as `--writes-work` is.
            if (value != null) return noValue(name);
            self.msg_types = true;
            self.consumed = true;
        } else if (std.mem.eql(u8, name, "--ownership-totals")) {
            // Hidden, as `--stage=ownership` is (ownership-checker.md
            // §16.11): the report's totals alone, for scripts.
            if (value != null) return noValue(name);
            self.ownership_totals = true;
            self.consumed = true;
        } else if (std.mem.eql(u8, name, "--ownership-skew-sites")) {
            // Hidden and test-only: the cross-check of the report against
            // the module check, shown to fire.
            if (value != null) return noValue(name);
            self.ownership_skew_sites = true;
            self.consumed = true;
        } else if (std.mem.eql(u8, name, "--ownership-both")) {
            // Hidden and test-only (ownership-v2.md §7.2): both checkers'
            // reports from one process, for the corpus harness's parity.
            if (value != null) return noValue(name);
            self.ownership_both = true;
            self.consumed = true;
        } else if (std.mem.eql(u8, name, "--ownership-below")) {
            // Hidden and test-only: v2's parameters' slots, for scripts.
            if (value != null) return noValue(name);
            self.ownership_below = true;
            self.consumed = true;
        } else if (std.mem.eql(u8, name, "--ownership-short-candidates")) {
            // Hidden and test-only: v2's groups validated from ⊥.
            if (value != null) return noValue(name);
            self.ownership_short_candidates = true;
            self.consumed = true;
        } else if (std.mem.eql(u8, name, "--ownership-flips")) {
            // Hidden and test-only (ownership-checker.md §24.6): what the
            // trusted-surface tests flip a word with, to see a pin fail.
            self.ownership_flips = value orelse return needsValue(name, "<flips>");
            self.consumed = true;
        }
        return null;
    }
};

fn parseDump(gpa: Allocator, args: []const [:0]const u8) Allocator.Error!Result {
    var s: Scanner(DumpSpecific) = .{};
    defer s.positionals.deinit(gpa);
    if (try s.scan(gpa, args)) |u| return .{ .usage = u };
    const stage = s.specific.stage orelse return .{ .usage = .init("beni: dump needs --stage=tokens|ast|bir|interface|raw|types|graph|dispatch|writes|ownership", .{}) };
    // A platform is a package of MODULES, so it changes what an import
    // resolves to and nothing else. The stages below it are a function of
    // one file's own bytes, and accepting the flag there would be a flag
    // that does nothing — the mistake `--source-maps` is refused to avoid
    // (backend.md §2).
    if (s.specific.platform != null and !stageResolvesImports(stage) and stage != .bir) {
        return .{ .usage = .init(
            "beni: --platform has no effect on --stage={t}; it applies to bir, interface, raw, types, graph, dispatch, writes and ownership",
            .{stage},
        ) };
    }
    // `--stage=interface` and `--stage=dispatch` also take a directory (a
    // whole project's interfaces or dispatch tables, checker.md §3 and
    // static-dispatch-spike.md §7.3); either way it is one path.
    if (s.positionals.items.len != 1) return .{ .usage = .init("beni: dump needs exactly one file", .{}) };
    if (s.specific.writes_work != null and stage != .writes) return .{ .usage = .init("beni: --writes-work applies to --stage=writes only", .{}) };
    if (s.specific.msg_types and stage != .writes) return .{ .usage = .init("beni: --msg-types applies to --stage=writes only", .{}) };
    if (s.specific.ownership_totals and stage != .ownership) return .{ .usage = .init("beni: --ownership-totals applies to --stage=ownership only", .{}) };
    if (s.specific.ownership_flips != null and stage != .ownership) return .{ .usage = .init("beni: --ownership-flips applies to --stage=ownership only", .{}) };
    if (s.specific.ownership_skew_sites and stage != .ownership) return .{ .usage = .init("beni: --ownership-skew-sites applies to --stage=ownership only", .{}) };
    if (s.specific.ownership_below and stage != .ownership) return .{ .usage = .init("beni: --ownership-below applies to --stage=ownership only", .{}) };
    if (s.specific.ownership_short_candidates and (stage != .ownership or s.common.ownership != .v2)) return .{ .usage = .init("beni: --ownership-short-candidates applies to --stage=ownership --ownership=v2 only", .{}) };
    if (s.specific.ownership_both and stage != .ownership) return .{ .usage = .init("beni: --ownership-both applies to --stage=ownership only", .{}) };
    if (s.specific.ownership_both and (s.specific.ownership_flips != null or (s.common.ownership orelse .v1) != .v1)) return .{ .usage = .init("beni: --ownership-both prints both checkers' reports; it takes neither --ownership-flips nor --ownership=v2 or v3", .{}) };
    if (s.common.ownership == .v3 and (s.specific.ownership_flips != null or s.specific.ownership_skew_sites or s.specific.ownership_below)) return .{ .usage = .init("beni: --ownership=v3 takes --ownership-totals only", .{}) };
    return .{ .command = .{ .dump = .{
        .common = s.common,
        .stage = stage,
        .positions = s.specific.positions,
        .platform = s.specific.platform,
        .writes_work = s.specific.writes_work,
        .msg_types = s.specific.msg_types,
        .ownership_totals = s.specific.ownership_totals,
        .ownership_both = s.specific.ownership_both,
        .ownership_skew_sites = s.specific.ownership_skew_sites,
        .ownership_flips = s.specific.ownership_flips,
        .ownership_below = s.specific.ownership_below,
        .ownership_short_candidates = s.specific.ownership_short_candidates,
        .file = s.positionals.items[0],
    } } };
}

/// Whether a dump stage runs the phases that resolve imports (checker.md
/// §4). The same set `main.zig` loads the core package for, and for the same
/// reason: below it, nothing knows another module exists.
pub fn stageResolvesImports(stage: Stage) bool {
    return switch (stage) {
        .tokens, .ast, .bir => false,
        .interface, .raw, .types, .graph, .dispatch, .writes, .ownership, .typekeys => true,
    };
}

/// Free what `parse` allocated for `command`.
pub fn deinitCommand(gpa: Allocator, command: Command) void {
    switch (command) {
        .build => |c| gpa.free(c.paths),
        .serve => |c| gpa.free(c.build.paths),
        .check => |c| gpa.free(c.paths),
        .fmt => |f| gpa.free(f.paths),
        .dump, .new, .skill, .version, .help => {},
    }
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

const testing = std.testing;

fn expectCommand(expected: Command, args: []const [:0]const u8) !void {
    const result = try parse(testing.allocator, args);
    switch (result) {
        .command => |c| {
            defer deinitCommand(testing.allocator, c);
            try testing.expectEqualDeep(expected, c);
        },
        .usage => |u| {
            std.debug.print("unexpected usage error: {s}\n", .{u.message()});
            return error.TestUnexpectedResult;
        },
    }
}

fn expectUsage(expected: []const u8, args: []const [:0]const u8) !void {
    const result = try parse(testing.allocator, args);
    switch (result) {
        .command => |c| {
            deinitCommand(testing.allocator, c);
            return error.TestUnexpectedResult;
        },
        .usage => |u| try testing.expectEqualStrings(expected, u.message()),
    }
}

test "version and help" {
    try expectCommand(.version, &.{"version"});
    try expectCommand(.help, &.{"help"});
    try expectCommand(.help, &.{"--help"});
    try expectUsage("beni: version takes no arguments", &.{ "version", "x" });
    try expectUsage("beni: help takes no arguments", &.{ "help", "check" });
}

test "missing and unknown subcommand" {
    try expectUsage("beni: missing subcommand; run 'beni help' for usage", &.{});
    try expectUsage("beni: unknown subcommand 'frobnicate'; run 'beni help' for usage", &.{"frobnicate"});
    try expectUsage("beni: unknown subcommand '--jobs=2'; run 'beni help' for usage", &.{ "--jobs=2", "check" });
}

test "check: paths and every common option" {
    try expectCommand(.{ .check = .{ .paths = &.{"src"} } }, &.{ "check", "src" });
    try expectCommand(.{ .check = .{
        .common = .{ .diagnostics = .json, .self_profile = "trace.json", .jobs = 4, .root = "src", .core = true, .core_root = "core" },
        .paths = &.{ "src", "tests/Main.beni" },
    } }, &.{ "check", "--diagnostics=json", "src", "--self-profile=trace.json", "--jobs=4", "--root=src", "--core", "--core-root=core", "tests/Main.beni" });
    // `--` ends options; a lone `-` is a path.
    try expectCommand(.{ .check = .{ .paths = &.{ "--jobs=9", "-" } } }, &.{ "check", "--", "--jobs=9", "-" });
}

test "check: usage errors" {
    try expectUsage("beni: check needs at least one path", &.{"check"});
    try expectUsage("beni: check needs at least one path", &.{ "check", "--jobs=2" });
    try expectUsage("beni: unknown option '--frob'; run 'beni help' for usage", &.{ "check", "--frob", "src" });
    try expectUsage("beni: unknown option '--frob'; run 'beni help' for usage", &.{ "check", "--frob=1", "src" });
    try expectUsage("beni: invalid value 'xml' for --diagnostics (expected text or json)", &.{ "check", "--diagnostics=xml", "src" });
    try expectUsage("beni: option '--diagnostics' needs a value: --diagnostics=text|json", &.{ "check", "--diagnostics", "src" });
    try expectUsage("beni: invalid value '0' for --jobs (expected a positive integer)", &.{ "check", "--jobs=0", "src" });
    try expectUsage("beni: invalid value 'many' for --jobs (expected a positive integer)", &.{ "check", "--jobs=many", "src" });
    try expectUsage("beni: option '--jobs' needs a value: --jobs=<n>", &.{ "check", "--jobs", "src" });
    try expectUsage("beni: option '--root' needs a value: --root=<dir>", &.{ "check", "--root=", "src" });
    try expectUsage("beni: option '--self-profile' needs a value: --self-profile=<path>", &.{ "check", "--self-profile", "src" });
    try expectUsage("beni: option '--core' does not take a value", &.{ "check", "--core=1", "src" });
    try expectUsage("beni: option '--core-root' needs a value: --core-root=<dir>", &.{ "check", "--core-root=", "src" });
    // `--check` belongs to fmt only.
    try expectUsage("beni: unknown option '--check'; run 'beni help' for usage", &.{ "check", "--check", "src" });
}

test "fmt: flags in any order" {
    try expectCommand(.{ .fmt = .{ .check = true, .to_ascii = true, .paths = &.{"a.beni"} } }, &.{ "fmt", "--check", "--to-ascii", "a.beni" });
    try expectCommand(.{ .fmt = .{ .check = true, .to_unicode = true, .paths = &.{"a.beni"} } }, &.{ "fmt", "--check", "--to-unicode", "a.beni" });
    try expectUsage("beni: unknown option '--migrate-unicode'; run 'beni help' for usage", &.{ "fmt", "--migrate-unicode", "a.beni" });
    try expectUsage("beni: unknown option '--migrate-lambda'; run 'beni help' for usage", &.{ "fmt", "--migrate-lambda", "a.beni" });
    try expectCommand(.{ .fmt = .{ .paths = &.{"src"} } }, &.{ "fmt", "src" });
    try expectCommand(.{ .fmt = .{ .check = true, .paths = &.{ "a.beni", "b.beni" } } }, &.{ "fmt", "a.beni", "--check", "b.beni" });
    try expectCommand(.{ .fmt = .{
        .common = .{ .diagnostics = .json, .jobs = 1, .core = true },
        .stdout = true,
        .paths = &.{"a.beni"},
    } }, &.{ "fmt", "--stdout", "--jobs=1", "--core", "--diagnostics=json", "a.beni" });
    try expectUsage("beni: fmt needs at least one path", &.{ "fmt", "--check" });
    try expectUsage("beni: fmt --check and --stdout are mutually exclusive", &.{ "fmt", "--check", "--stdout", "a.beni" });
    try expectUsage("beni: option '--check' does not take a value", &.{ "fmt", "--check=yes", "a.beni" });
    try expectUsage("beni: unknown option '--stage'; run 'beni help' for usage", &.{ "fmt", "--stage=ast", "a.beni" });
}

test "dump: stage, positions, exactly one file" {
    try expectCommand(.{ .dump = .{ .stage = .ast, .file = "Main.beni" } }, &.{ "dump", "--stage=ast", "Main.beni" });
    try expectCommand(.{ .dump = .{
        .common = .{ .root = "src", .core = true },
        .stage = .tokens,
        .positions = true,
        .file = "src/Main.beni",
    } }, &.{ "dump", "src/Main.beni", "--positions", "--core", "--root=src", "--stage=tokens" });
    try expectCommand(.{ .dump = .{ .stage = .bir, .file = "M.beni" } }, &.{ "dump", "--stage=bir", "M.beni" });
    // Listed since slice 4 (ownership-checker.md §2.4, §28.3).
    try expectCommand(.{ .dump = .{ .stage = .ownership, .file = "src" } }, &.{ "dump", "--stage=ownership", "src" });
    // Hidden too (§16.11): the totals alone, and only for that stage.
    try expectCommand(.{ .dump = .{ .stage = .ownership, .ownership_totals = true, .file = "src" } }, &.{ "dump", "--stage=ownership", "--ownership-totals", "src" });
    try expectUsage("beni: --ownership-totals applies to --stage=ownership only", &.{ "dump", "--stage=types", "--ownership-totals", "M.beni" });
    try expectCommand(.{ .dump = .{ .stage = .ownership, .ownership_both = true, .file = "src" } }, &.{ "dump", "--stage=ownership", "--ownership-both", "src" });
    try expectUsage("beni: --ownership-both applies to --stage=ownership only", &.{ "dump", "--stage=types", "--ownership-both", "M.beni" });
    try expectCommand(.{ .dump = .{ .stage = .ownership, .ownership_skew_sites = true, .file = "src" } }, &.{ "dump", "--stage=ownership", "--ownership-skew-sites", "src" });
    try expectUsage("beni: --ownership-skew-sites applies to --stage=ownership only", &.{ "dump", "--stage=types", "--ownership-skew-sites", "M.beni" });
    try expectCommand(.{ .dump = .{ .stage = .ownership, .ownership_below = true, .file = "src" } }, &.{ "dump", "--stage=ownership", "--ownership-below", "src" });
    try expectUsage("beni: --ownership-below applies to --stage=ownership only", &.{ "dump", "--stage=types", "--ownership-below", "M.beni" });
    try expectCommand(.{ .dump = .{ .common = .{ .ownership = .v2 }, .stage = .ownership, .ownership_short_candidates = true, .file = "M.beni" } }, &.{ "dump", "--stage=ownership", "--ownership=v2", "--ownership-short-candidates", "M.beni" });
    try expectUsage("beni: --ownership-short-candidates applies to --stage=ownership --ownership=v2 only", &.{ "dump", "--stage=ownership", "--ownership-short-candidates", "M.beni" });
    try expectUsage("beni: --ownership-both prints both checkers' reports; it takes neither --ownership-flips nor --ownership=v2 or v3", &.{ "dump", "--stage=ownership", "--ownership-both", "--ownership=v2", "M.beni" });
    try expectCommand(.{ .dump = .{ .stage = .interface, .file = "M.beni" } }, &.{ "dump", "--stage=interface", "M.beni" });
    try expectCommand(.{ .dump = .{ .stage = .types, .file = "M.beni" } }, &.{ "dump", "--stage=types", "M.beni" });
    try expectCommand(.{ .dump = .{ .stage = .graph, .file = "src" } }, &.{ "dump", "--stage=graph", "src" });
    try expectUsage("beni: dump needs --stage=tokens|ast|bir|interface|raw|types|graph|dispatch|writes|ownership", &.{ "dump", "Main.beni" });
    try expectUsage("beni: option '--stage' needs a value: --stage=tokens|ast|bir|interface|raw|types|graph|dispatch|writes|ownership", &.{ "dump", "--stage", "Main.beni" });
    try expectUsage("beni: invalid value 'cst' for --stage (expected tokens, ast, bir, interface, raw, types, graph, dispatch or writes)", &.{ "dump", "--stage=cst", "Main.beni" });
    try expectUsage("beni: dump needs exactly one file", &.{ "dump", "--stage=ast" });
    try expectUsage("beni: dump needs exactly one file", &.{ "dump", "--stage=ast", "A.beni", "B.beni" });
    try expectUsage("beni: option '--positions' does not take a value", &.{ "dump", "--stage=ast", "--positions=1", "A.beni" });
}

test "build: the platform is required, --release is accepted, and maps are on in development" {
    try expectCommand(.{ .build = .{ .platform = "node", .paths = &.{"src"} } }, &.{ "build", "--platform=node", "src" });
    try expectCommand(.{ .build = .{
        .common = .{ .root = "src", .jobs = 2 },
        .platform = "./platforms/node",
        .out = "dist",
        .paths = &.{ "src", "vendor" },
    } }, &.{ "build", "--platform=./platforms/node", "src", "--out=dist", "--root=src", "--jobs=2", "vendor" });
    try expectUsage("beni: build needs --platform=<name>", &.{ "build", "src" });
    try expectUsage("beni: build needs at least one path", &.{ "build", "--platform=node" });
    try expectUsage("beni: option '--platform' needs a value: --platform=<name>", &.{ "build", "--platform", "src" });
    try expectUsage("beni: option '--out' needs a value: --out=<dir>", &.{ "build", "--platform=node", "--out=", "src" });
    // `--release` is accepted and reaches the command, and it takes no
    // value (backend.md §2). It writes no maps unless asked (§11.2).
    try expectCommand(
        .{ .build = .{ .platform = "node", .release = true, .source_maps = false, .paths = &.{"src"} } },
        &.{ "build", "--platform=node", "--release", "src" },
    );
    try expectCommand(
        .{ .build = .{ .platform = "node", .release = true, .library = true, .source_maps = false, .out = "dist", .paths = &.{"src"} } },
        &.{ "build", "--platform=node", "--release", "--library", "--out=dist", "src" },
    );
    try expectUsage("beni: option '--release' does not take a value", &.{ "build", "--platform=node", "--release=yes", "src" });
    // Maps are a development build's default; `--source-maps` says so and
    // `--no-source-maps` turns them off.
    try expectCommand(
        .{ .build = .{ .platform = "node", .paths = &.{"src"} } },
        &.{ "build", "--platform=node", "--source-maps", "src" },
    );
    try expectCommand(
        .{ .build = .{ .platform = "node", .source_maps = false, .paths = &.{"src"} } },
        &.{ "build", "--platform=node", "--no-source-maps", "src" },
    );
    try expectCommand(
        .{ .build = .{ .platform = "node", .release = true, .source_maps = false, .paths = &.{"src"} } },
        &.{ "build", "--platform=node", "--release", "--no-source-maps", "src" },
    );
    // A release build writes maps when asked for them (§11.2).
    try expectCommand(
        .{ .build = .{ .platform = "node", .release = true, .paths = &.{"src"} } },
        &.{ "build", "--platform=node", "--release", "--source-maps", "src" },
    );
    try expectUsage(
        "beni: --source-maps and --no-source-maps contradict each other",
        &.{ "build", "--platform=node", "--no-source-maps", "--source-maps", "src" },
    );
    try expectUsage("beni: option '--source-maps' does not take a value", &.{ "build", "--platform=node", "--source-maps=yes", "src" });
    try expectUsage("beni: option '--no-source-maps' does not take a value", &.{ "build", "--platform=node", "--no-source-maps=yes", "src" });
}

test "check and dump take --platform; fmt does not, and neither does a per-file stage" {
    // It was `build`'s alone until 2026-09-18, and that was an accident of
    // the flag arriving with the backend rather than a decision: `check` is
    // what an editor, a hook, CI, a daemon and an LSP run, and no real
    // program resolves without its platform (frontend.md §1, boundary.md
    // §5.3).
    try expectCommand(
        .{ .check = .{ .platform = "node", .paths = &.{"src"} } },
        &.{ "check", "--platform=node", "src" },
    );
    try expectCommand(
        .{ .check = .{ .common = .{ .jobs = 2 }, .platform = "./platforms/node", .paths = &.{ "src", "vendor" } } },
        &.{ "check", "--platform=./platforms/node", "--jobs=2", "src", "vendor" },
    );
    try expectUsage("beni: option '--platform' needs a value: --platform=<name>", &.{ "check", "--platform", "src" });
    try expectUsage("beni: option '--platform' needs a value: --platform=<name>", &.{ "check", "--platform=", "src" });
    // `dump` takes it for the stages that RESOLVE imports, and refuses it
    // for the ones that are a function of the file's own bytes rather than
    // accepting a flag that does nothing (backend.md §2's `--source-maps`
    // rule).
    for ([_][:0]const u8{ "--stage=interface", "--stage=raw", "--stage=types", "--stage=graph", "--stage=dispatch", "--stage=writes" }) |stage| {
        const result = try parse(testing.allocator, &.{ "dump", stage, "--platform=node", "M.beni" });
        switch (result) {
            .command => |c| {
                defer deinitCommand(testing.allocator, c);
                try testing.expectEqualStrings("node", c.dump.platform.?);
            },
            .usage => |u| {
                std.debug.print("unexpected usage error: {s}\n", .{u.message()});
                return error.TestUnexpectedResult;
            },
        }
    }
    try expectUsage(
        "beni: --platform has no effect on --stage=ast; it applies to bir, interface, raw, types, graph, dispatch, writes and ownership",
        &.{ "dump", "--stage=ast", "--platform=node", "M.beni" },
    );
    try expectUsage(
        "beni: --platform has no effect on --stage=tokens; it applies to bir, interface, raw, types, graph, dispatch, writes and ownership",
        &.{ "dump", "--platform=node", "--stage=tokens", "M.beni" },
    );
    // `fmt` resolves nothing: formatting is per file.
    try expectUsage("beni: unknown option '--platform'; run 'beni help' for usage", &.{ "fmt", "--platform=node", "a.beni" });
}

// The two flags of `fast-compiler.md` §8, and the property that makes them
// "hidden": they parse everywhere `--jobs` does, and `beni help` does not
// list them. A flag the usage text advertises is product surface and would
// have to be supported forever; these two are diagnostic surface.
test "the hidden flags parse, take no value, and are absent from the usage text" {
    try expectCommand(
        .{ .check = .{ .common = .{ .roundtrip_interfaces = true }, .paths = &.{"src"} } },
        &.{ "check", "--roundtrip-interfaces", "src" },
    );
    try expectCommand(
        .{ .check = .{ .common = .{ .iface_hash = true }, .paths = &.{"src"} } },
        &.{ "check", "--iface-hash", "src" },
    );
    try expectCommand(
        .{ .check = .{
            .common = .{ .jobs = 8, .roundtrip_interfaces = true, .iface_hash = true },
            .paths = &.{"src"},
        } },
        &.{ "check", "--iface-hash", "--jobs=8", "--roundtrip-interfaces", "src" },
    );
    // Every command takes them, because every command that resolves runs the
    // checker: `build` and `dump` both have to be able to prove the same
    // thing `check` does.
    try expectCommand(
        .{ .build = .{ .common = .{ .roundtrip_interfaces = true }, .platform = "node", .paths = &.{"src"} } },
        &.{ "build", "--platform=node", "--roundtrip-interfaces", "src" },
    );
    try expectCommand(
        .{ .dump = .{ .common = .{ .roundtrip_interfaces = true }, .stage = .raw, .file = "M.beni" } },
        &.{ "dump", "--stage=raw", "--roundtrip-interfaces", "M.beni" },
    );
    try expectUsage(
        "beni: option '--roundtrip-interfaces' does not take a value",
        &.{ "check", "--roundtrip-interfaces=1", "src" },
    );
    try expectUsage("beni: option '--iface-hash' does not take a value", &.{ "check", "--iface-hash=yes", "src" });
    // Hidden: `beni help` prints `usage`, and `usage` says nothing of them.
    try testing.expect(std.mem.indexOf(u8, usage, "--roundtrip-interfaces") == null);
    try testing.expect(std.mem.indexOf(u8, usage, "--iface-hash") == null);
    try testing.expect(std.mem.indexOf(u8, usage, "iface") == null);
    try testing.expect(std.mem.indexOf(u8, usage, "roundtrip") == null);

    // The third, appended 2026-09-19 with `backend.md` §9's refusal of
    // `Debug` under `--release`. It is `build`'s alone —
    // nothing else emits — and it is hidden for the same reason: the corpus
    // harness needs it to keep running the `--release` second pass over the
    // 24 `run/` fixtures that use `Debug.log`, and a user does not.
    try expectCommand(
        .{ .build = .{ .platform = "node", .release = true, .allow_debug = true, .source_maps = false, .paths = &.{"src"} } },
        &.{ "build", "--platform=node", "--release", "--allow-debug", "src" },
    );
    try expectCommand(
        .{ .build = .{ .platform = "node", .allow_debug = true, .paths = &.{"src"} } },
        &.{ "build", "--platform=node", "--allow-debug", "src" },
    );
    try expectUsage("beni: option '--allow-debug' does not take a value", &.{ "build", "--platform=node", "--allow-debug=1", "src" });
    // It is not `check`'s, `fmt`'s or `dump`'s: those emit nothing, so there
    // is no refusal for it to lift.
    try expectUsage("beni: unknown option '--allow-debug'; run 'beni help' for usage", &.{ "check", "--allow-debug", "src" });
    try testing.expect(std.mem.indexOf(u8, usage, "--allow-debug") == null);
    try testing.expect(std.mem.indexOf(u8, usage, "allow-debug") == null);

    // `--allow-unchecked-workers` was the workers landing's launch gate,
    // removed 2026-11-07 (`workers.md`, *Launch amendment*): like any
    // removed flag it is now an unknown option, for `build` and `check`.
    try expectUsage("beni: unknown option '--allow-unchecked-workers'; run 'beni help' for usage", &.{ "build", "--platform=node", "--allow-unchecked-workers", "src" });
    try expectUsage("beni: unknown option '--allow-unchecked-workers'; run 'beni help' for usage", &.{ "check", "--allow-unchecked-workers", "src" });

    // `--roundtrip-dispatch` is a fourth, and on `Common` for its twin's
    // reason: a round-trip test may pass it to `dump` as well as to
    // `check` and `build`.
    try expectCommand(
        .{ .check = .{ .common = .{ .roundtrip_dispatch = true }, .paths = &.{"src"} } },
        &.{ "check", "--roundtrip-dispatch", "src" },
    );
    try expectCommand(
        .{ .dump = .{ .common = .{ .roundtrip_dispatch = true }, .stage = .dispatch, .file = "M.beni" } },
        &.{ "dump", "--stage=dispatch", "--roundtrip-dispatch", "M.beni" },
    );
    try expectCommand(
        .{ .build = .{
            .common = .{ .roundtrip_interfaces = true, .roundtrip_dispatch = true },
            .platform = "node",
            .paths = &.{"src"},
        } },
        &.{ "build", "--platform=node", "--roundtrip-interfaces", "--roundtrip-dispatch", "src" },
    );
    try expectUsage(
        "beni: option '--roundtrip-dispatch' does not take a value",
        &.{ "check", "--roundtrip-dispatch=1", "src" },
    );
    try testing.expect(std.mem.indexOf(u8, usage, "--roundtrip-dispatch") == null);
    try testing.expect(std.mem.indexOf(u8, usage, "dispatch-") == null);

    // `--roundtrip-frontend` is the fifth, and the first that is not the
    // checker's. It is on `Common` because `dump --stage=bir` is the
    // identity oracle it is asserted against.
    try expectCommand(
        .{ .check = .{ .common = .{ .roundtrip_frontend = true }, .paths = &.{"src"} } },
        &.{ "check", "--roundtrip-frontend", "src" },
    );
    try expectCommand(
        .{ .dump = .{ .common = .{ .roundtrip_frontend = true }, .stage = .bir, .file = "M.beni" } },
        &.{ "dump", "--stage=bir", "--roundtrip-frontend", "M.beni" },
    );
    try expectCommand(
        .{ .fmt = .{ .common = .{ .roundtrip_frontend = true }, .stdout = true, .paths = &.{"M.beni"} } },
        &.{ "fmt", "--stdout", "--roundtrip-frontend", "M.beni" },
    );
    try expectUsage(
        "beni: option '--roundtrip-frontend' does not take a value",
        &.{ "check", "--roundtrip-frontend=1", "src" },
    );
    try testing.expect(std.mem.indexOf(u8, usage, "--roundtrip-frontend") == null);
    try testing.expect(std.mem.indexOf(u8, usage, "frontend") == null);

    // `--msg-types`, the page fuzzer's (browser-direct.md §8.3): `dump
    // --stage=writes`'s alone, since the write-set pass finds the programs.
    try expectCommand(
        .{ .dump = .{ .stage = .writes, .msg_types = true, .file = "M.beni" } },
        &.{ "dump", "--stage=writes", "--msg-types", "M.beni" },
    );
    try expectUsage("beni: option '--msg-types' does not take a value", &.{ "dump", "--stage=writes", "--msg-types=1", "M.beni" });
    try expectUsage("beni: --msg-types applies to --stage=writes only", &.{ "dump", "--stage=types", "--msg-types", "M.beni" });
    try expectUsage("beni: unknown option '--msg-types'; run 'beni help' for usage", &.{ "check", "--msg-types", "src" });
    try testing.expect(std.mem.indexOf(u8, usage, "msg-types") == null);

    // `--ownership-everywhere` (ownership-checker.md §30.7): `check` and
    // `build` enforce with it, and `dump --stage=ownership` reports under
    // the same rows, so it is on `Common`.
    try expectCommand(
        .{ .check = .{ .common = .{ .ownership_everywhere = true }, .platform = "node", .paths = &.{"src"} } },
        &.{ "check", "--ownership-everywhere", "--platform=node", "src" },
    );
    try expectCommand(
        .{ .dump = .{ .common = .{ .ownership_everywhere = true }, .stage = .ownership, .file = "M.beni" } },
        &.{ "dump", "--stage=ownership", "--ownership-everywhere", "M.beni" },
    );
    try expectUsage(
        "beni: option '--ownership-everywhere' does not take a value",
        &.{ "check", "--ownership-everywhere=1", "src" },
    );
    try testing.expect(std.mem.indexOf(u8, usage, "everywhere") == null);

    // `--ownership=v1|v2` (ownership-v2.md §7.2): on `Common`, so the diff
    // can dump every root under both.
    try expectCommand(
        .{ .dump = .{ .common = .{ .ownership = .v2 }, .stage = .ownership, .file = "M.beni" } },
        &.{ "dump", "--stage=ownership", "--ownership=v2", "M.beni" },
    );
    try expectCommand(
        .{ .check = .{ .common = .{ .ownership = .v1 }, .platform = "node", .paths = &.{"src"} } },
        &.{ "check", "--ownership=v1", "--platform=node", "src" },
    );
    try expectCommand(
        .{ .dump = .{ .common = .{ .ownership = .v3 }, .stage = .ownership, .file = "M.beni" } },
        &.{ "dump", "--stage=ownership", "--ownership=v3", "M.beni" },
    );
    try expectUsage("beni: --ownership=v3 takes --ownership-totals only", &.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-below", "M.beni" });
    try expectUsage("beni: option '--ownership' needs a value: --ownership=v1|v2|v3", &.{ "check", "--ownership=v4", "src" });
    try expectUsage("beni: option '--ownership' needs a value: --ownership=v1|v2|v3", &.{ "check", "--ownership", "src" });
    try testing.expect(std.mem.indexOf(u8, usage, "--ownership") == null);

    // The two differential switches of a build (ownership-v2.md §7.3),
    // hidden; the list sanitiser is a development build's.
    try expectCommand(
        .{ .build = .{ .platform = "node", .sanitize_lists = true, .records_in_place = true, .paths = &.{"src"} } },
        &.{ "build", "--platform=node", "--sanitize-lists", "--records-in-place", "src" },
    );
    try expectUsage("beni: --sanitize-lists is for development builds, not --release", &.{ "build", "--platform=node", "--sanitize-lists", "--release", "src" });
    try expectUsage("beni: option '--records-in-place' does not take a value", &.{ "build", "--platform=node", "--records-in-place=1", "src" });
    try expectUsage("beni: unknown option '--sanitize-lists'; run 'beni help' for usage", &.{ "check", "--sanitize-lists", "src" });
    try testing.expect(std.mem.indexOf(u8, usage, "sanitize-lists") == null);
    try testing.expect(std.mem.indexOf(u8, usage, "records-in-place") == null);
    try expectCommand(
        .{ .build = .{ .platform = "node", .lists_in_place = true, .paths = &.{"src"} } },
        &.{ "build", "--platform=node", "--lists-in-place", "src" },
    );
    // The release optimiser is inside the oracle (research report 141).
    try expectCommand(
        .{ .build = .{ .platform = "node", .lists_in_place = true, .release = true, .source_maps = false, .paths = &.{"src"} } },
        &.{ "build", "--platform=node", "--lists-in-place", "--release", "src" },
    );
    try expectUsage("beni: --lists-in-place and --sanitize-lists are two oracles; give one", &.{ "build", "--platform=node", "--lists-in-place", "--sanitize-lists", "src" });
    try testing.expect(std.mem.indexOf(u8, usage, "lists-in-place") == null);
}

test "--cache-build-id is check's and build's, hidden, and nobody else's" {
    // `fast-compiler.md` §8: its bytes replace the compiler build id in the
    // key, so a fixture can prove that a compiler change discards the whole
    // cache without building a second compiler.
    try expectCommand(
        .{ .check = .{ .cache = .{ .build_id = "pretend" }, .paths = &.{"src"} } },
        &.{ "check", "--cache-build-id=pretend", "src" },
    );
    try expectCommand(
        .{ .build = .{
            .cache = .{ .build_id = "pretend" },
            .platform = "node",
            .paths = &.{"src"},
        } },
        &.{ "build", "--platform=node", "--cache-build-id=pretend", "src" },
    );
    try expectUsage(
        "beni: option '--cache-build-id' needs a value: --cache-build-id=<s>",
        &.{ "check", "--cache-build-id", "src" },
    );
    try expectUsage(
        "beni: option '--cache-build-id' needs a value: --cache-build-id=<s>",
        &.{ "check", "--cache-build-id=", "src" },
    );
    // Not `fmt`'s and not `dump`'s: neither produces a cacheable result, and
    // a flag that is accepted and does nothing is the mistake `--source-maps`
    // is refused to avoid (`frontend.md` §1).
    try expectUsage(
        "beni: unknown option '--cache-build-id'; run 'beni help' for usage",
        &.{ "fmt", "--cache-build-id=x", "src" },
    );
    try expectUsage(
        "beni: unknown option '--cache-build-id'; run 'beni help' for usage",
        &.{ "dump", "--stage=raw", "--cache-build-id=x", "M.beni" },
    );
    // Hidden, like the two flags above it.
    try testing.expect(std.mem.indexOf(u8, usage, "--cache-build-id") == null);
}

test "usage text mentions every subcommand" {
    for ([_][]const u8{ "build", "check", "fmt", "dump", "version", "help", "--diagnostics", "--self-profile", "--jobs", "--root", "--core", "--core-root", "--explain", "--pattern-budget", "--stage", "--positions", "interface", "--platform", "--out", "--source-maps", "--no-source-maps", "--release", "--library", "--cache-dir", "--no-cache", "new", "serve", "--watch", "--poll-interval", "--port", "--host", "--no-reload" }) |word| {
        try testing.expect(std.mem.indexOf(u8, usage, word) != null);
    }
}

fn expectCommandWith(expected: Command, args: []const [:0]const u8, defaults: Defaults) !void {
    const result = try parseWith(testing.allocator, args, defaults);
    switch (result) {
        .command => |c| {
            defer deinitCommand(testing.allocator, c);
            try testing.expectEqualDeep(expected, c);
        },
        .usage => |u| {
            std.debug.print("unexpected usage error: {s}\n", .{u.message()});
            return error.TestUnexpectedResult;
        },
    }
}

test "a project's build defaults fill what the command line leaves out, field by field" {
    const project: Defaults = .{ .platform = "browser-tea", .paths = &.{"src"}, .out = "dist" };
    try expectCommandWith(
        .{ .build = .{ .platform = "browser-tea", .out = "dist", .paths = &.{"src"} } },
        &.{"build"},
        project,
    );
    // The command line wins.
    try expectCommandWith(
        .{ .build = .{ .platform = "node", .out = "o", .paths = &.{"lib"} } },
        &.{ "build", "--platform=node", "--out=o", "lib" },
        project,
    );
    try expectCommandWith(
        .{ .build = .{ .platform = "browser-tea", .out = "out", .paths = &.{"src"} } },
        &.{"build"},
        .{ .platform = "browser-tea", .paths = &.{"src"} },
    );
    // `"base"` is the project's alone, and it must end in `/`.
    try expectCommandWith(
        .{ .build = .{ .platform = "browser", .base = "/app/", .paths = &.{"src"} } },
        &.{"build"},
        .{ .platform = "browser", .paths = &.{"src"}, .base = "/app/" },
    );
    const bad_base = try parseWith(testing.allocator, &.{"build"}, .{ .platform = "node", .paths = &.{"src"}, .base = "/app" });
    try testing.expectEqualStrings("beni: beni.json's \"build\" \"base\" must be a URL path ending in '/', not '/app'", bad_base.usage.message());
    for ([_][]const u8{ "/", "./", "/a/b/", "https://cdn.example/x/" }) |good| try testing.expect(validBase(good));
    for ([_][]const u8{ "", "/app", "/a b/", "/\"x/", "/<x>/" }) |bad| try testing.expect(!validBase(bad));
    // Without them, the messages are what they were.
    try expectUsage("beni: build needs --platform=<name>", &.{"build"});
    const no_paths = try parseWith(testing.allocator, &.{"build"}, .{ .platform = "node", .paths = &.{} });
    try testing.expectEqualStrings("beni: build needs at least one path", no_paths.usage.message());
}

test "build --watch, and --poll-interval only with it" {
    try expectCommand(
        .{ .build = .{ .platform = "node", .watch = true, .poll_interval_ms = 20, .paths = &.{"src"} } },
        &.{ "build", "--platform=node", "--watch", "--poll-interval=20", "src" },
    );
    try expectUsage("beni: --poll-interval needs --watch", &.{ "build", "--platform=node", "--poll-interval=20", "src" });
    try expectUsage("beni: invalid value '0' for --poll-interval (expected a positive number of milliseconds)", &.{ "build", "--watch", "--poll-interval=0", "src" });
    try expectUsage("beni: option '--watch' does not take a value", &.{ "build", "--watch=1", "src" });
    try expectUsage("beni: unknown option '--watch'; run 'beni help' for usage", &.{ "check", "--watch", "src" });
}

test "serve: build's flags with --watch implied, and its own" {
    try expectCommand(
        .{ .serve = .{ .build = .{ .platform = "browser", .watch = true, .paths = &.{"src"} } } },
        &.{ "serve", "--platform=browser", "src" },
    );
    try expectCommand(
        .{ .serve = .{
            .build = .{ .platform = "browser", .watch = true, .release = true, .source_maps = false, .poll_interval_ms = 30, .out = "dist", .paths = &.{"src"} },
            .port = 0,
            .host = "::1",
            .reload = false,
        } },
        &.{ "serve", "--port=0", "--host=::1", "--no-reload", "--release", "--poll-interval=30", "--out=dist", "--platform=browser", "src" },
    );
    try expectCommandWith(
        .{ .serve = .{ .build = .{ .platform = "browser-tea", .watch = true, .paths = &.{"src"} } } },
        &.{"serve"},
        .{ .platform = "browser-tea", .paths = &.{"src"} },
    );
    try expectUsage("beni: serve needs --platform=<name>", &.{ "serve", "src" });
    try expectUsage("beni: serve needs at least one path", &.{ "serve", "--platform=node" });
    try expectUsage("beni: invalid value '70000' for --port (expected 0 to 65535)", &.{ "serve", "--port=70000", "src" });
    try expectUsage("beni: option '--no-reload' does not take a value", &.{ "serve", "--no-reload=1", "src" });
    try expectUsage("beni: unknown option '--port'; run 'beni help' for usage", &.{ "build", "--port=1", "src" });
}

test "new: one directory and a template" {
    try expectCommand(.{ .new = .{ .dir = "app" } }, &.{ "new", "app" });
    try expectCommand(.{ .new = .{ .template = .node, .dir = "cli" } }, &.{ "new", "--platform=node", "cli" });
    try expectUsage("beni: new needs exactly one directory", &.{"new"});
    try expectUsage("beni: new needs exactly one directory", &.{ "new", "a", "b" });
    try expectUsage("beni: new has templates for browser-tea and node, not 'browser'", &.{ "new", "--platform=browser", "a" });
}

test "skill: locate, and install with its two flags" {
    try expectCommand(.{ .skill = .locate }, &.{"skill"});
    try expectCommand(.{ .skill = .{ .install = .{ .dir = "x/skills" } } }, &.{ "skill", "install", "x/skills" });
    try expectCommand(.{ .skill = .{ .install = .{ .dir = "x", .link = true, .force = true } } }, &.{ "skill", "--force", "install", "--link", "x" });
    try expectCommand(.{ .skill = .{ .install = .{ .dir = "--odd" } } }, &.{ "skill", "install", "--", "--odd" });
    try expectUsage("beni: skill install needs exactly one directory", &.{ "skill", "install" });
    try expectUsage("beni: skill install needs exactly one directory", &.{ "skill", "install", "a", "b" });
    try expectUsage("beni: skill has one subcommand, install, not 'remove'", &.{ "skill", "remove", "a" });
    try expectUsage("beni: --link needs skill install", &.{ "skill", "--link" });
    try expectUsage("beni: --force needs skill install", &.{ "skill", "--force" });
    try expectUsage("beni: option '--link' does not take a value", &.{ "skill", "install", "--link=1", "a" });
    // None of the common options: a flag that does nothing is refused.
    try expectUsage("beni: unknown option '--jobs'; run 'beni help' for usage", &.{ "skill", "--jobs=1" });
}

test "the project root is --root, before --" {
    try testing.expectEqualStrings("app", rootArg(&.{ "build", "--root=app", "src" }).?);
    try testing.expectEqual(@as(?[]const u8, null), rootArg(&.{ "build", "--", "--root=app" }));
    try testing.expect(wantsProject(&.{"serve"}));
    try testing.expect(!wantsProject(&.{ "check", "src" }));
}

test "--checker is gone with v1: an unknown option" {
    // `checker-v2.md` §20.1: the hidden, test-only `--checker=v1|v2` was
    // deleted with the old checker, so it is an ordinary unknown option,
    // on every command that checks.
    try expectUsage("beni: unknown option '--checker'; run 'beni help' for usage", &.{ "check", "--checker=v2", "src" });
    try expectUsage("beni: unknown option '--checker'; run 'beni help' for usage", &.{ "build", "--platform=node", "--checker=v1", "src" });
    try expectUsage("beni: unknown option '--checker'; run 'beni help' for usage", &.{ "dump", "--stage=types", "--checker=v2", "M.beni" });
    try testing.expect(std.mem.indexOf(u8, usage, "--checker") == null);
}

test "--check-call-graph is build's, hidden, and takes no value" {
    // A test instrument (#685): `build`'s alone, since only a build runs the
    // release specialiser, whose call graph it checks.
    try expectCommand(
        .{ .build = .{ .platform = "node", .release = true, .check_call_graph = true, .source_maps = false, .paths = &.{"src"} } },
        &.{ "build", "--platform=node", "--release", "--check-call-graph", "src" },
    );
    try expectUsage("beni: option '--check-call-graph' does not take a value", &.{ "build", "--platform=node", "--check-call-graph=1", "src" });
    try expectUsage("beni: unknown option '--check-call-graph'; run 'beni help' for usage", &.{ "check", "--check-call-graph", "src" });
    try testing.expect(std.mem.indexOf(u8, usage, "call-graph") == null);
}

test "--points-to-largest is build's, hidden, and takes no value" {
    // A measuring instrument (`plans/type-directed-points-to.md` slice 0):
    // `build`'s alone, since only a build runs the release specialiser.
    try expectCommand(
        .{ .build = .{ .platform = "node", .release = true, .points_to_largest = true, .source_maps = false, .paths = &.{"src"} } },
        &.{ "build", "--platform=node", "--release", "--points-to-largest", "src" },
    );
    try expectUsage("beni: option '--points-to-largest' does not take a value", &.{ "build", "--platform=node", "--points-to-largest=1", "src" });
    try expectUsage("beni: unknown option '--points-to-largest'; run 'beni help' for usage", &.{ "check", "--points-to-largest", "src" });
    try testing.expect(std.mem.indexOf(u8, usage, "points-to") == null);
}

test "--rep-keys is build's, hidden, and takes no value" {
    // The corpus's window on the representation keys
    // (`plans/type-directed-points-to.md` slice 3): `build`'s alone, since
    // only a build lowers.
    try expectCommand(
        .{ .build = .{ .platform = "node", .release = true, .rep_keys = true, .source_maps = false, .paths = &.{"src"} } },
        &.{ "build", "--platform=node", "--release", "--rep-keys", "src" },
    );
    try expectUsage("beni: option '--rep-keys' does not take a value", &.{ "build", "--platform=node", "--rep-keys=1", "src" });
    try expectUsage("beni: unknown option '--rep-keys'; run 'beni help' for usage", &.{ "check", "--rep-keys", "src" });
    try testing.expect(std.mem.indexOf(u8, usage, "rep-keys") == null);
}
