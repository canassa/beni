## 2026-12-10 17:45 CET — Port slice D1: every browser-inline page is fuzzed

**What I did**

- Gave `browser-inline` the `--fuzz` build (#2803): the mount has its dispatcher whatever its
  events need and hands it to `Inline.fuzzMount` first thing, which sets
  `globalThis.__beniFuzz = { send, programs }`, the send going through the dispatch guard.
  Specified first as an amendment of `browser-inline.md` §8.3; a note in `browser-direct.md`'s
  fuzz contract. A plain build's JavaScript does not change.
- The walker fuzzes every `browser/inline/` page as a `browser/tea/` page (`fuzzCases`): the
  page fuzz in its page case, a value-fuzz case of its own. 441 pages: 440 page-fuzzed, 435
  value-fuzzed; `no-fuzz.txt` names `MissingRoot` (its builds differ at the load by §6's
  decision), `no-value-fuzz.txt` five pages with #2872.
- The fuzzer now runs a fixture's setup steps before the load: 98 inline pages mount at an element
  their script makes, and without it both builds only threw at the load. It marks an element given
  a pointer listener, so inline pages draw `pointer` steps (a broken `pointermove` in a release
  build was caught by hand).
- `page_fuzz_test.zig` runs on `browser-inline` builds; two tests stay on `browser-tea` until F2.
- From the review: a value-fuzz case whose dump lists no program now fails (it passed as a second
  fuzz of view events), which also exposed four `browser/tea/` pages, listed with #2872; the
  mount check now runs on inline pages through `__beniFuzz.programs`.
- Gate time, `zig build gates -j2`, warm cache, two alternating pairs on a loaded machine:
  master 436.7 s wall / 2634.6 CPU-s and 312.7 / 2099.9; this branch 402.7 / 2733.7 and
  252.4 / 2225.6. CPU +100 to +126 s (+4 to +6 %); the wall time is within the noise.

**What I learned**

- A fuzz of two builds that both throw at the load agrees on nothing: the fuzzer had never
  set a page up as its script does, so pages that mount at an element were not fuzzed at all.
- An empty message types dump made a value-fuzz case quietly a second page fuzz; the fault
  is the fuzzer's to report, and it hid four tea pages too.
