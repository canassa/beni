## 2026-12-10 16:14 CET — own3: lost holders and functions a holder knows

**What I did**

- #2862 (code reader CR27 F1). A holder that loses its function parameter (`Just g`, a record, its
  answer) and writes a cell after it handed it there was never asked whether the function keeps that
  cell: `flowCode`'s lost branch returned before the `rewritesOf and keepsOwn` check, and
  `flowDraft`'s lost branch did not copy `rewrites` into the draft, so `fwd g = hold g` published no
  `rewrites`. A lost holder now asks what a calling holder asks (`rewritesLost`: `keepsOwn`, the
  function's own function parameters under the write, its captured functions composed under the
  write), and `flowDraft` copies `rewrites` on every path. The hole was there from v3's first commit
  (2cdaac2079): the live programs are accepted at e22c75218e, 8573e3cf17, its parent ee781fc5fa,
  09e6c67d03 and dde3f95e41.
- #2864 (blind round FC), taken into the same lane. A holder that hands the function it runs a
  function it knows itself (`runP f l = f same l`) names no source for it, and the caller read the
  answer of that function as holding no cell. A holder's contract now names those functions per
  parameter of the function (`Fn.hands`, `Made`, as `Contract.answers` does); the caller reads
  their answers (`handedAnswer`) and flows them where it would hand the default (`defaultParams`).
  `Block` version 6, `Enforce` checks the codes fit the BIR.
- The adversarial reviewer found one hole in the first version: the hands path skipped the
  default's `rewrites` refusal, so a callback keeping what `same` answered was accepted while the
  holder wrote the list after. The default refusal stands under a write now. The `hsup` sweep then
  found a second: a function that stores in a cell the list it hands the known code. That cell
  escapes where the caller reads it through the answer (`escapeStoredFresh`).
- Kernel §6 rule 2: *A holder that loses it*, *A function the holder knows*, and a sentence in
  *What a function in a default location may ask*.
- Fixtures: `run/RewritesLost(Live)` (five holders), `browser/inline/RecordRewritesLost(Live)`,
  `run/HolderKnownFn(Live)` (eight shapes); every live one was accepted and wrong before.

**What I learned**

- An empty supply at a function's location meant two things: no cell, and a function the holder
  knows. Only a contract fact can tell them apart without losing the dead twins.
- The default's escape of what a holder hands was what kept the caller-hands-`same` form sound; a
  precise path that replaces the default must carry every question the default answered
  (`rewrites`, stored fresh cells), not just the answer.
- Other lanes' blind-round programs whose `PLATFORM` names a copy of a platform under their own
  (now deleted) worktree do not build; running them on the real `browser-inline`, as CR27 did,
  reproduces its verdicts exactly.
