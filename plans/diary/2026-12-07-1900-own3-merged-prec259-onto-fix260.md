## 2026-12-07 19:00 CET — own3: merge of the cell store-back and the iterates word

**What I did.** Merged `own3-prec259` (`Frame.storeNamed`, the `iterates`
word on `Js.each`) into the v3 branch at fix260's head. One conflict, in
`tests/blackbox/ownership-v2-known.txt`: both sides appended lines, and
both were kept. No code changed beyond the conflict, and no artifact
version moved. Gates exit 0. The v3 dumps of 3011 roots differ in
summaries only (fewer `E` marks and `held` sets in `Js.each` callers, no
`!` on some fresh results), and every exit code is the same. The ledger's
verdicts are identical before and after. The browser/inline pages and the
handed-back sweep ran under `--mode=both`.

**What I learned.** A merge whose two sides append to one sorted-by-slice
list needs no care beyond keeping every line; the harness reads the lines
as a set.
