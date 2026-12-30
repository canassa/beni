## 2026-12-26 13:44 CET — release inlining at the module top, and a sweep oracle gap

**What I did**

- #3228: `--release` stopped with `INTERNAL ERROR: renaming went wrong on '$i'` when a top-level constant was
  the one call of a function with a `Log` statement. The cause is in the specialiser, not in `Opt.zig` or
  `Rename.zig`. `Spec.inlineAt` writes a function called once at its call. At a top-level `const` (the `.decl`
  form) it gives the names of the body's own statement list whole-program names, because that list becomes
  part of the module body. The `.stmt` and `.tail_stmt` forms at the module top did not. The inlined constant
  puts `Log$info(s)` at the module top as a call statement. The next count writes `Log.info`, and through it
  `Log.log`, there with its locals as locals of one top-level statement that the next one reads. The renamer
  gives each top-level statement its own scope, so it refused the name. The fix: every form but `.expr` at the
  module top names the body's own bindings as globals.
- Fixtures `run/ReleaseInlineAtModuleTop` and `browser/inline/ReleaseInlineAtModuleTop`, red with the base
  binary under `--release`, green after.
- #2871 does not reproduce at cbe271bb17 on `browser-inline` or `browser-tea`. The undeclared name there is a
  source local (`loud`), not a `$i` copy name, so it is not this root. One of the markup-let placement fixes
  since dde3f95e41 probably fixed it.
- #3230: `run.mjs` now judges a `node` program that only the `--records-in-place --sanitize-lists` leg refuses.
  Its plain run is compared with a `copynode` build's run, and the verdict ends with `norec`. `--sanitize-lists`
  alone needs `--records-in-place` on `node`, so `copynode` is the oracle. blindSC's events template now gives
  `events-base`, `events-more-1` and `events-more-2` as `SAME norec`, release leg included. Before, they were
  `REFUSED`.

**What I learned**

- Every Spec pass that writes a statement list into another list must ask whether the destination is the
  module body. In that case every name that the list declares at its own level is a top-level binding.
- A generator that puts the once-called function at many top-level sites (constant, record, tuple, pipe, let
  block, chained constant, list, `Just`, a markup constant) finds the shape quickly. In a sample of the base
  binary's builds, 24 of 371 programs crashed.
