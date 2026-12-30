## 2026-12-30 11:56 CET — audit: flags and negative controls

**What I did.** Two audits the owner approved (#3383, #3384). For every flag `beni help` lists
and every hidden one `src/Cli.zig` parses, a real run showed whether it changes the output, the
exit code, the files or the diagnostics. For each check the gates rely on, one input or one
sabotage made it fail, or did not. This branch adds the negative controls that were cheap and
fixes two small defects:

- `run/SanitiserTrapsFalseWord`: a test platform whose word says `borrowed` and whose
  JavaScript keeps the list. The checker trusts the word and accepts the `List.set`; the
  development build prints its golden, and the sanitised pass must trap
  (`.sanitize-lists-crash`). No fixture showed the list sanitiser trap before.
- `build_test`: the same with a record and `--sanitize-records`, which no test showed trapping
  either; and `--sanitize-records` on a chain that copies records is now refused, as
  `--sanitize-lists` is. It was accepted and judged nothing.
- `--explain`'s help text: `unit_discarded` is on by default for the program; the flag extends
  it and `prepend_in_loop` to core and the platforms. The `--stage` error now names `ownership`.

**What I learned.**

- `new` accepts every common flag and uses none (`--self-profile` writes no file); `fmt` and
  `dump` drop several; `build --iface-hash` prints nothing (#3387).
- The list and record sanitisers trap only on an accepted write, and on master the checker
  accepts no unsafe one. A false platform word is the input that makes them fire without
  sabotage, because platform words are trusted.
- The sweeps' `oracle.mjs` judges a sabotaged in-place build `DIFF output`, but nothing in the
  gates runs it. `--check-call-graph` fires when the graph misses (a one-line sabotage of
  `Spec.checkCallGraph` made a release build throw), but no test shows it. The skill gate's
  three checks fail on a bad block, a stale `api-*.md` and a missing flag, and no test feeds
  them one.
- The determinism tests run hand-picked projects at `--jobs=1` and `--jobs=8`, not the corpus as
  `CLAUDE.md` rule 5 says.
