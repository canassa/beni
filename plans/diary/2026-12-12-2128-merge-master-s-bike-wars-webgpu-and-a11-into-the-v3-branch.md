## 2026-12-12 21:28 CET — merge master's Bike Wars, WebGPU and A11 into the v3 branch

**What I did**

- Merged `origin/master` (833cad47e9: B5 Bike Wars, F0 refusal texts, D2's run against
  `browser-reference`, A10 WebGPU on `browser-inline`, A11 lowering limits, the Chrome fix, the
  licence) into `ownership-v2-design-review` (a0c7b1da81). Five conflicts.
- Resolutions: the markup interface is 1.49 (master's 1.45, `programViewLetSlots`, after the
  branch's 1.48), `inline` targets it, and the code comments that named master's 1.45 say 1.49;
  `inline.zig`'s binding entry keeps both kinds, the branch's `renew` and master's `view_lets`;
  `ported.txt` takes master's removal of the F0 lines and keeps the branch's `StarRecord` line;
  `StarRecord` keeps v3's golden; `trusted-surface.txt` keeps both sides' rows.
- The gate then failed once: `ShowIdentityWrites`'s value fuzz against `browser-reference`. On
  this branch a `Show` keyed by identity over a record makes a new body when the write set may
  make the record another object (`browser-inline.md` §8.2, amended 2026-11-27); the reference
  keeps it by `===`. The page already lists that difference, so `no-oracle.txt` names it.
- The reviewer found `ShowAndBranches`'s `no-oracle.txt` line stale: #2530's difference is the
  one #2729 fixed on this branch, and the page now shows what the reference shows. The line is
  gone, and #2530 says so.
- v3 refuses none of the pages master moved to `browser-inline`: the 22 new `browser/inline`
  pages, the 135 `browser/gpu` pages (their platform is now layered on `browser-inline`) and
  Bike Wars. No pin, no issue, no example stop. Bike Wars plays its golden in eight builds of
  the example: copying, `--sanitize-lists`, with `--sanitize-records`, `--lists-in-place`, the
  plain build users get, and the release of each of three.

**Evidence**

- `zig build gates` exit 0.
- v3 dumps of every ownership root, a0c7b1da81 against the merge: 0 accepted to refused; 11
  refusals gone, all of `Gpu.Types`, `Browser.Image` and `Browser.Video` defaults that master
  made functions of `⊤`; 22 new roots, none refused.
- Ledger of the real roots: 1 603 demands, 1 571 accepted, 32 refused, before and after.
- Sweeps, `--mode=both`: the `browser/inline` pages (620 SAME, 59 REFUSED, each pinned, 46
  BOTHFAIL worker pages that run only in Chrome, 4 PLAINFAIL projects with nested modules the
  sweep does not pass), `handed-back` (2 592 REFUSED), `function-values` (374 SAME, 1 586
  REFUSED), `dicts` (971 SAME, 6 193 REFUSED): no TRAP, DIFF, SHTRAP or SHDIFF.
- One adversarial reviewer: one finding (the stale line above), fixed; also noted that
  `browser-inline.md` now says "interface 1.45" for both the branch's `selector_group` and
  master's view `let`s, as the merge convention keeps master's numbers in its amendments.

**What I learned**

- Master's differential run plays every `browser/inline` page on `browser-reference`, so a
  rule the branch decided differently from the copying reference shows up as a fuzz difference,
  and a difference the branch fixed leaves a stale `no-oracle.txt` line that nothing fails on.
- The sweep runner passes only a program's top-level `.beni` files; an example with nested
  modules is checked by building the example project itself in each leg.
