## 2026-12-22 14:05 CET — a sharded sweep workflow on hosted runners

**What I did**

- Wrote `.github/workflows/sweep.yml` (#3060). It is started only by `workflow_dispatch` and runs on `ubuntu-latest`. A build job makes the ReleaseSafe beni of a commit (`zig build beni-fmt-check`) and, if asked, the LLVM ReleaseFast one. Both are built for `-Dcpu=baseline`. A matrix of 1 to 20 shard jobs runs one script from the dispatched ref, with `SHARD`, `SHARDS`, `BENI_SAFE`, `BENI_FAST`, `BENI_SRC` and `OUT`. A merge job makes one artifact and fails if a shard is missing or failed. `contents: read`, no secret, actions pinned by SHA.
- Wrote `.github/actions/nix`, which installs Nix on a hosted runner and fetches the dev shell. It is the same file as ci355's #3062, so whichever PR lands second has no conflict there.
- Added `run.mjs --shard=K/N`, and made master's `run.mjs` report a killed build or run as `TIMEOUT`. Wrote the agent's how-to in `bench/ownership-sweeps/README.md`.
- First proof run, on a throwaway branch with a temporary `push` trigger. It ran `ex.mjs`'s 34 560 programs through `c54e78b7ac`'s `run.mjs --mode=both`, 20 shards. Total time 40 min, of which the build took 14.5 min (ReleaseSafe 156 s, ReleaseFast 664 s). The shards took 310 to 1 280 s each. The result was 15 852 SAME and 18 708 REFUSED, with no fault.
- Second run: the PR's own `--shard`, `args` and `fast=false`, over 5 144 programs in 3 shards. The partition was exact. A third run after the merge of #3062 gave the same verdicts, byte for byte.
- Local comparison on azathoth (`--jobs=2`): it was stopped at 12 946 programs (a prefix: families A to D and part of E), because azathoth was needed by the round set. All 12 946 are identical to the hosted run.

**What I learned**

- A workflow file on a non-default branch runs on `push` from that branch's own copy. So a proof trigger can live on the throwaway branch only, and never on the PR branch.
- `cachix/install-nix-action` puts the job's token in the world-readable `/etc/nix/nix.conf` even when you give it no token: its `action.yml` sets `GITHUB_TOKEN` itself.
- `$((SHARDS - 1))` reads `020` as octal. A count that is checked with `^[0-9]+$` and then used in arithmetic loses shards silently.
- The runners' speed for the same work varies 4 times. They are for verdicts, not timings.
- At `--jobs=2` on a loaded azathoth (load 20 to 45), the local half of the proof judges about 30 programs a minute, so a full local run needs most of a day. On the hosted runners the same 34 560 programs take 40 minutes.
