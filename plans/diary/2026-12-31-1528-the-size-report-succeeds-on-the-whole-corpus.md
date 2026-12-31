## 2026-12-31 15:28 CET — the size report succeeds on the whole corpus

**What I did.** `node bench/size.mjs` exited 1 on master (#2704): 512 programs of
`tests/corpus/run` did not build. One was `run/core/TopLevelJsRefSuspendingCallback`, built
without the `--core` that the corpus harness gives it. The other 511 were fixtures that the
ownership checker must refuse. `size.mjs` now builds a program in `core/` with `--core`, and
skips a fixture that has a `.sanitize-lists-refuses` golden and no `.expected`: a line with the
reason, and `programs_skipped` on the total line. The run exits 0 with 1163 programs measured
and 511 skipped, and no other program's figures moved.

**What I learned.** The issue said that the script stops and prints no total line. It did print
one: a failed build only sets the exit code, and the total silently leaves the program out. Look
at the exit code of an instrument, not only at its last line. `test-bench` is in neither the
gates nor CI, and it was red on master for three other reasons (#3492). A `--release` build that
fails does not even set the exit code (#3493).
