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
