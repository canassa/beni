## 2026-12-23 08:04 CET — Name the ownership checker without a version

**What I did**

- With v1 and v2 deleted, the owner's order was to remove every mention of v3. This was done in two commits, plus a third that answers the review and a fourth that blesses goldens.
- **The rename commit:**
  - `src/own3/` became `src/own/`, and the kernel document became `ownership-kernel.md`.
  - 1 005 marker files, three bench scripts and two test files lost the version.
  - So did the identifiers, the profile event, the panic texts and the test names.
  - The sweep runner and the ledger lost their checker flags. `bench/ownership-everywhere.mjs` was deleted, because it diffed two checkers.
- **The comment commit:** about 600 lines of fixture intent comments, marker reasons and code comments now say "the checker". Where a line compared checkers, v1 or v2 is still named, as history.
- **Evidence for the rename:**
  - Against the base, the dumps of 3 942 roots are identical, apart from the one renamed fixture's name.
  - The sweep matches the base.

**What I learned**

- A worker's fingerprint hashes the source bytes of every module in its build. Editing a comment in `platforms/browser-base/Hosted.beni` moved four `emit/` goldens, so a comment-only commit is not output-neutral.
- A scripted substitution that treats the start of a comment line as the start of a sentence is wrong for wrapped comments. The text came out as "the ownership checker / The checker reads". It also rewrote "Source Map v3", which is the format's version. The reviewer found both.
- The first `--exclude` pathspecs did not apply to `bench/**/results/`, so the grep counted data files. The working form is `:(exclude,glob)bench/**/results/**`.
