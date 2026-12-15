## 2026-12-11 08:53 CET — the differential run against browser-reference

**What I did.** The last pull request of slice D2 (#2804): every `browser/inline/` page's
value-fuzz case now also plays the page on `browser-reference` (`browser-reference.md` §7, §8).
`fuzz.mjs` has an oracle mode: the body in normal form (`driver.mjs`'s `serialise`, `normal`),
the page's own script played on both builds before seed 1 (§7.2's groups; the kinds §7.2 did not
place are placed in an amendment), and the log patterns counted, a pattern that takes out no line
a fault. `corpus_test.zig` builds side b with the toy compiler (`BENI_REFERENCE_EXE`), retargets a
project's own platform layer, writes a second spec with a digest of its own and plays both specs
in one Node process. `tests/corpus/browser/inline/no-oracle.txt` fails closed: a stale line
or an unanchored pattern fails the walk. A page with no value-fuzz case gets a case of its own
for the run, with no message as a value (§8). Of 631 pages (after a rebase onto A8), 603 are compared (37
of them with log lines their `view` writes taken out, one label per pattern); 27 are listed, 1
more is in `no-fuzz.txt`. The review made the script play on past a throw, as the driver does, and made a
script step that cannot run on `browser-inline` a fault: the 51 Chrome-only `Worker` pages had
every `click-wait` failing on both sides, so they play their seed alone.

The first run of all 601 candidate pages found 148 differences. Most were the reference's own
defects, each fixed under a normative point and written into §4 and §6 as amendments: the fuzz
hook's start data never reached a page whose markup did not import the runtime; an `<output>`'s
`value` was carried as a control's; an event on an element a dispatch removed was dropped, which
`browser-direct.md` §4.2 decides is delivered; the focus could not go back to a disabled button;
a file control's `value` was written; the namespace came from the vocabulary row, not from where
the parser puts the element (an SVG `<title>` was HTML's); a literal handler crashed the lowering;
`workerStop`/`workerStopped` were missing. One was happy-dom's: a `<select>` that enters the
document selects its first option again. 37 pages differed only in the lines their `view`
writes. Five differences are findings, each an issue: #2925 (`browser-inline` runs a command
body after the next queued update), #2926 (a subscription key that arrives in a dispatch hears
its values on `browser-inline` only), #2927 (a step that acts on one element twice meets the
reference's new element), #2928 (a constant `open` the user closed), #2929 (a message
argument's effect at every render) and, after the rebase onto A8, #2952 (the markup a `raw`
attribute made is made again on the reference). Two pages are known defects (#2675, #2530) and one a
happy-dom difference (`MathMarkup`).

**What I learned.** Most of the first run's differences were in the oracle, not in
`browser-inline`: an oracle needs its own first run against the whole corpus before its
differences mean anything. Triage outside `zig build` (the safe and toy compilers, the platform
directory given by path, the driver run by hand) took minutes per pass where a locked gates run
took most of an hour. The whole gates' CPU moved by ±15% between two runs of one tree on the
shared machine, so the run's cost was measured by timing its own work: 130 s for the 592 builds
(warm, about 5%) and 193 s more for the plays (cold).
