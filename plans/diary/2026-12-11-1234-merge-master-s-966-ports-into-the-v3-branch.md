## 2026-12-11 12:34 CET — merge master's #966 ports into the v3 branch

**What I did**

- Merged `origin/master` (c965b2a08a: #966's C2–C4, D1–D3, A1–A7, A9, B4, `browser-reference`)
  into `ownership-v2-design-review` (895728ce47), then master again (708fbd79d9: A8, raw HTML and
  Trusted Types). Eleven conflicts the first time, two the second.
- Resolutions: `browser-inline.md` keeps both sides' text; `group`'s arm takes master's `.value`
  and keeps the branch's `Show` renewal for `.region`; `hoistedRead` keeps the branch's several
  placements of a read and applies master's fence crossing to whichever placement bound it; the
  markup interface is 1.48 (the branch's 1.42–1.46, master's 1.43 and 1.44 as 1.47 and 1.48;
  `inline` targets 1.48 and gains `trusted_types`, the reference lowering 1.47); `Inputs` runs on
  `browser-inline` with the branch's record model; `ownership-v2-known.txt` is master's re-keyed
  lines with the branch's own additions and deletions re-keyed the same way (a script: 5 669 lines
  added, 187 deleted); `ported.txt` and `word-bodies.txt` keep both sides' lines.
- After the merge: `StarRecord` names `browser-reference` as its copying build (D3's note); the 21
  `build/bad/everywhere/` fixtures of v1's codes and `BlockRowsOuterRead` say `.ownership-v1`,
  because the copying twin of `browser-inline` keeps `"ownership": "v3"`; `Burst` stays on
  `browser`, whose `dom` lowering keeps a handler's closure (on `browser-inline` the handler is
  read at the event, and v3 accepts it); `reference_test.zig` denies the branch's interface names.
- v3 refused every worker page master moved: `Worker.program` wrote the caller's record and then
  handed it to the host, and v3 reads that escape as before the write. `program` now builds a record
  of its own, as `newPeer` does (#2949 for v3's reading).
- v3 refuses eight safe pages master moved; each is pinned with its exact refusals and a precision
  issue: `MarkupValues`, `StatefulNested`, `TemplateChildren`, `VerifyAttributeOrder`,
  `SkippedCallsLive`, `TemplateOwnedRows`, `ValuePathEvents` (#2947) and `LogCommandContext`
  (#2948). No example stopped.
- Harness: the page fuzzer sends a `structuredClone` of each drawn message (under happy-dom it sent
  the same object again, and `ImportedEntryRecord`'s `update` wrote it in place); the message types
  dump copies a project's text imports; two branch pages joined #2872's `no-value-fuzz.txt` lines;
  the sweep runner passes `--parser=parse5.mjs` as the corpus harness does.

**Evidence**

- `zig build gates` exit 0 on the first merge and on the second.
- v3 dumps of every ownership root, the v3 head against the final head: 0 accepted to refused, 5
  refused to accepted, all on `browser/tea` pages that `ownership-roots.mjs` now dumps on
  `browser-inline` (`KeptLetInPlace`, `LetMarkupHandler`, `PointerInput`); built for
  `browser-inline` under the list and record oracles, each shows what its plain build shows.
- Ledger of the real roots: 1 606 demands, 39 refused, to 1 603 and 38 (the worker module left
  `platforms/browser`).
- Sweeps, `--mode=both`, on the final compiler: the `browser/inline` pages, `handed-back` (2 592
  REFUSED), `function-values` (374 SAME, 1 586 REFUSED), `dicts` (971 SAME, 6 193 REFUSED): no
  TRAP, DIFF, SHTRAP or SHDIFF.
- `examples/sternhalma`, `steer` and `todo/page` show their corpus goldens under `--sanitize-lists`
  and `--sanitize-records`.
- One adversarial reviewer: no finding. The worker pages run only in Chrome and were not run.

**Stopped at Bike Wars**

- Master then moved `examples/bike-wars` to `browser-inline` (B5, a4034c59b9). v3 refuses it,
  six writes: `Game.beni` 127:19, `call Maybe.map <value>.bikes=`, `.explosions=`,
  `.bikes.green.direction=`, `.trail=`, `.weapon=` ("later-use: it is read again at 128:19", the
  `Maybe.withDefault model` after `Maybe.map (handleInput model _)`, which reads `model` only when
  the key is `Nothing` and nothing was written), and `Main.beni` 12:5, `entry Game.update
  model.explosions[*].ticksLeft=` ("unknown": the explosions reach a list of markup values,
  #2947's kind). Both read as safe. An example is not pinned, so this push stops before B5: the
  branch head is the second merge, and B5 waits for a decision.

**What I learned**

- A copying twin made by removing `"lists"` keeps every other key, so on a branch whose platform
  names a checker the twin is judged by that checker; a fixture of another checker must say so.
- A fuzzer that hands a program a value has to hand it a new one at each send once records are
  written in place: a replay and a burst reuse the drawn value.
- `cd dir && (a) & (b) &` runs `b` in the old directory; give every background job its own
  absolute paths.
