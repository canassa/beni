## 2026-12-30 17:31 CET — beni builds with Zorg, measured against Zig 0.17

**What I did**

- Moved the whole project from Zig 0.17 to Zorg, the owner's fork (#3364). The changes:
  - every dev shell, CI, the sweep workflow, the scripts, `.envrc` and the docs;
  - the pin is now `0.17.1+zorg.15`, as release tarballs with a sha256 for each platform;
  - a new `-Dbackend=llvm|self_hosted` option for `zig-out/bin/beni`, and its term in the build id.
- The pin went from zorg.12 to zorg.14 to zorg.15, by the owner's order. `gates`, `gates -Dllvm` and
  `test-playground` passed on each version. `test-perf` has the same five failures on each, and on
  `master` with Zig too (#3320).
- Measured Zig 0.17.0 against zorg.14 back to back, as CPU cycles. I measured five variants of
  beni, how long each takes to build and how fast it runs. I also measured the gates and the
  watcher (on zorg.15). The results are in research report 173.

**What I learned**

- A self-hosted beni from Zorg is 2.1 to 3.4 times faster than one from Zig. A self-hosted build
  takes 18 to 30 % fewer cycles. An LLVM beni is the same speed from either compiler.
- With Zorg the watcher rebuilds in 1.5 s after its first two edits. With Zig 0.17 at this load it
  took as long as a cold build, and once it panicked (`FileBusy`).
- CLAUDE.md's "gates take about 6 s with nothing changed" was stale. Every black-box test runs
  again on each invocation: they depend on a `node --version` step that has side effects, and the
  cache is poisoned for each process. So the gates take minutes, and the run hashes skip only Node.
- On a shared machine, hold the build lock for one measurement at a time. One long lock block
  stopped other lanes' gates for two hours.
