## 2026-12-06 19:29 CET — The sweep's fifth leg builds the real platform

**What I did**

- `bench/ownership-sweeps/run.mjs`: the fifth leg (SHDIFF/SHTRAP/RSHDIFF/RSHTRAP) now builds on the real
  `platforms/<name>`. A page judged on a copy of `browser-inline` (no `"lists"` key, so a build with no flags
  copies) is rebuilt on the real platform named by the copy's manifest `name` (`shippedPlatform`). The leg is four
  builds, not two: development cold and warm on one `--cache-dir` (SHW verdicts), and `--release` with the cache
  and with `--no-cache` (RSH). Each is judged against the copying plain run of its mode. Header and README say so.
- `corpus.mjs`: a project directory `X/` beside `X.beni` gets the sweep directory `X-dir`; `NavigateCommands`
  and `NavigateCommands-dir` no longer share one and are both SAME.
- Proof: a local mutant, not committed (`recordUpdateInPlace` skips its first store when `records_v3_plain`), on
  five corpus pages on a copy platform: the old leg said SAME on four (the fifth did not build in the harness's
  copy), the new leg said SHDIFF, SHDIFF, SHTRAP, SHTRAP.
- All 448 `browser/inline` pages under `--mode=both`: 426 SAME, 22 REFUSED (the pinned `Live` refusals), 0 faults.

**What I learned**

- With no flag, a copy platform that lacks `"lists"` has `ownership_v3_platform` but not `enforce_ownership`, so it
  copies: the old leg compared two copying builds, and the blind rounds needed `shipped.sh` for it.
