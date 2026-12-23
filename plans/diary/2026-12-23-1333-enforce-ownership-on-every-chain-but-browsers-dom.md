## 2026-12-23 13:33 CET — enforce ownership on every chain but browser's dom

**What I did**

- Slice 1 of #2569 on #3121: every chain enforces the ownership checker's list demands, `node`,
  `cloudflare`, `--library` and a check with no platform included. `browser` and `browser-tea` (a
  chain on `browser`'s `dom` lowering) enforce nothing until #966 deletes them, the owner's decision
  of today. Record demands are enforced where the lowering writes records in place (`inline`), or
  under the hidden `--records-in-place`, which `check` takes now too.
- `--ownership-everywhere`, the manifest's `"lists"` key and the copying twin are gone. 543 `run/`
  goldens and page goldens of fixtures that a plain build now refuses retired; their `-refuses`
  markers say what is refused.
- A test platform may say `"copyingOracle": true` (the manager's reading of the owner's goal, to be
  confirmed): `browser-reference` stays the copying oracle `browser-inline` is compared against.
  `build.zig` refuses the key outside `tests/`, and the compiler refuses it on a directory outside
  a `tests/platforms/`.
- A function value whose every write is of a record's field slot is a record's line, so it does
  not stop a build that writes no record in place. Before, every Worker with a record-updating
  handler was refused on `cloudflare`.
- The core pack's maker now compiles the shipped lowerings: whether a chain writes records in
  place is a term of every walked key, and a maker without lowerings keyed `browser-inline`'s rows
  as a chain that does not.

**What I learned**

- Enforcement on `node` means every `node` build walks, and a walked run's cache key is the
  transitive one (#2718). A comment in a leaf now checks every importer again: about 27 tests of
  the firewall cutoff fail. Slice 1 cannot land green before #2718.
- A walk's limit is an error for a module of the program, also when the module writes nothing
  (#1640). Deep-type programs that built on `node` (the abuse and WebAssembly depth tests,
  `OwnershipAnnotationDag`) are now refused.
- `playground/src/Syntax.beni`, a real program, is refused under `--library`: an exported `line`
  writes the list in its state parameter, and host JavaScript holds that state.

**Later the same day (15:03)**

- #1640, the manager's call: a limit in a module that can make no write demand is no error, and
  the cap is not raised (`Check.writesNothing`). What the limit touched still publishes nothing,
  so an importer that writes through it is refused and one that only reads it is accepted. A
  `check_test` pins both sides; `ownership-kernel.md` §8 has the dated line.
- The playground copies the stack of the state the editor shares between calls (`List.copy`).
- A call whose callee writes a field slot is a record's write, also when the argument's cells are
  unknown (a value a schema decoded) and when the slot is below a type variable. A `node` build
  copies records, so eight `run/` fixtures that were refused as list writes run again.
- A platform's top-level alias of a writer (`ins = Dict.insert`) is no write of its own; a
  `foreign` that does not suspend parks no fiber, so evidence handed to one is no fiber window.
- `emit/` fixtures can pin a refusal: a `--library` export that writes its parameter is refused,
  so three shape goldens retired. A writer's `output_path_collision` is not a release refusal.

**What I learned, later**

- The record/list split of a refusal decides whether it stops a `node` build. It was read off the
  caller's atoms, which say nothing of their kind when the value is unknown. The callee's written
  location says it.

**Later again (16:27)**

- An adversarial review found two defects. First, `--sanitize-lists` and `--lists-in-place` on a
  chain that copies records wrote records in place: they are now refused without
  `--records-in-place`. Second, `writesNothing` was narrower than the walk's own reading of a
  call. Both are fixed. Coverage that the retired shape goldens lost is #3123.
- On a chain that copies records, a record update is no write, so a wide record module that only
  updates its records keeps its limit as no error.
- `Frame.eval` nests at most 1 024 calls deep (`Check.max_eval_depth`). The WebAssembly compiler
  runs on V8's stack and overflowed on long arithmetic chains between 2 048 and 3 072 deep.
- A safe build's check of a location's path walked the whole path at each entry. A record
  nested 4 095 deep took 40 s to check, and the no-thread compiler's deep-tree test timed out.

**What I learned, again**

- A test that pinned "the limit is an error" stays a time bound when the limit is no error. Its
  verdict follows the decision, and its time budget does not change.
- Some `bench/corpus` programs export functions that write their parameters under `--library`.
  The design refuses those, and the benchmark programs stay as they are.

**The `bench/corpus` exports (17:55)**

- The manager's decision: the `--library` refusals in `bench/corpus` are right, because the host
  may keep what it passes. Each of the eight sites now copies once at the boundary, with a
  comment, and no export is removed. `DictExtra`'s folds use a private `insertWithOwn` on the
  dictionary they own, so they still copy nothing. `FormValidation.all` copies a validator's
  errors before `++` adds to them, and `NotesApp.editSelected` copies the notes before
  `editNote` writes them. The size baseline moves; it is measured after slices 2 and 3.
