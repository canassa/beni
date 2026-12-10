## 2026-12-10 16:54 CET — port slice B4: Sternhalma on browser-inline

**What I did.** `examples/sternhalma/beni.json` names `browser-inline` (#2799). The example's
sources did not change: A1 (#2786) made them build there. Its page `browser/tea/Sternhalma`
builds the example's sources through `_expected.sources`, and they still build on `browser-tea`,
so the page was copied, not moved, to `browser/inline/Sternhalma` (plan §4, the exception for the
7 source-sharing pages, first branch): the `tea/` page stays green until F2. The inline copy has
the `tea/` page's golden and Chrome golden byte for byte; I did not bless anything, because
`browser-inline` gives the same transcript in development and release. The play script under
`examples/sternhalma/play` replays to the same `sternhalma.expected` byte for byte on both builds.
The ledger line is `moved`. The v1/v2 parity net needed the two `ownership-v2-known.txt` lines
that the `tea/` page already has, keyed by the new path. `PORTING.md`, the play script's header
and the site's lede name the new platform; `examples/build-pages.mjs` needed no change. The
example also builds clean under `--ownership=v3`.

**What I learned.** A `tea/` page that reads an example's sources is built for `browser-tea` by
its directory, not by the example's `beni.json`, so changing the manifest does not break it: both
Sternhalma pages pass on the same sources. Keeping the `tea/` page is the branch of the exception
that keeps `browser-tea`'s correctness fixes tested until F2; B1 took the other one for Steer.
