## 2026-12-28 22:44 CET — sweeps read refusals from JSON diagnostics

**What I did**

- #3308: since #3302 no build prints `refused: <code>`, and `bench/ownership-sweeps/run.mjs` read that text,
  so every refused program was `PLAINFAIL`. `run.mjs` and `row-words.mjs` now build with
  `--diagnostics=json` and read code and position from the array (`diagnostics.mjs`, new). The verdict is
  `REFUSED <code> <file:line:col>` again, `<code>` now the diagnostic code (`list_still_used`), not the old
  cause word (`supply`, `later-use`).
- From the adversarial review: a sanitised build that fails with an error that is no checker refusal
  (`internal`, a `prerender_failed` that trapped) was a passing `REFUSED`, before #3302 too. It is now
  `CRASH <code> <where>`. `RIPCRASH`'s detail is read from the `internal` diagnostic.
- Sweep run 52390242268 on the first commit: eight generators and the corpus, 8 756 programs. 5 708 REFUSED
  and 1 PLAINFAIL (`corpus/run/core`, a core fixture), where the same sets on 249d939e0b gave 5 697 and 8. Program
  for program, the only changes are 9 new corpus fixtures and 7 corpus fixtures that went from PLAINFAIL to
  REFUSED `list_still_used`: the old text never said `refused:` for them. Faults were the same.

**What I learned**

- The flag is `--diagnostics=json`, not `--report=json`. It has `code`, `severity` and `span`, so there is no
  compiler gap. Under `build` the array is one line on stderr.
- Old `REFUSED` codes were the cause word of the message, so tallies by code before and after #3308 do not
  compare. Tallies by verdict do.
