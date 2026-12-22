## 2026-12-22 12:54 CET — CI back on GitHub's hosted runners

**What I did**

- Moved every job of `ci.yml`, `pages.yml`, `claude.yml` and
  `claude-code-review.yml` from `[self-hosted, azathoth]` to
  `ubuntu-latest` (#3061, the owner: "disable the CI on azathoth, let's run
  everything on github").
- Replaced the host's Nix with `.github/actions/nix`: `cachix/install-nix-action`
  pinned by commit (Nix 2.36.1, installer checked against its pinned SHA-256),
  then the dev shell. Same interface as the sweep workflow's action (#3060).
- Replaced `.github/ci-cache.sh` and its OIDC-proved writes with
  `actions/cache`: restored on every run, saved only by a push to master (and
  the nightly run, for Chrome). Dropped `id-token: write` from three jobs.
- Put back the AppArmor sysctl for Chromium's sandbox, and pinned
  `claude-code-action` by commit.

**What I learned**

- `install-nix-action` always writes the job's GitHub token into
  `/etc/nix/nix.conf` (its action.yml sets `GITHUB_TOKEN`, and an empty
  `github_access_token` input falls back to it). That file is world-readable,
  so it undid `persist-credentials: false`. The shared action deletes the
  line and fails if it stays. The adversarial reviewer found it.
- A Nix store cache does not pay on hosted runners: a cold dev shell from
  cache.nixos.org took 19 to 23 s (28 s for `workers`, Zig from ziglang.org
  included); the old hosted store cache took 13 to 36 s to restore, and took
  2 to 4 GiB of the 10 GB actions/cache budget from the Zig caches.
- Cold on hosted (no Zig or run-hash cache): `tests` 1 693 to 1 986 s against
  750 to 950 s on azathoth; the full Chrome corpus 955 s against 406 to 528 s;
  Lean 659 s. All under their timeouts. Warm numbers exist only after the
  merge, because a pull request saves nothing; #3063 measures eviction then.
- The Claude Code Review run skips itself on a pull request that changes its
  workflow file ("workflow validation"); `@claude` on a comment uses
  master's `claude.yml` and works.
- One cold `tests` run on hosted failed: `browser/inline/IframeSrcdoc.beni
  [value fuzz]` hit the 120 s hang guard. Its seed is fixed and it passed in
  every other hosted run and in the re-run, so the case sits near the guard on
  4 vCPUs. The guard stays; #3066 measures where its time goes.
