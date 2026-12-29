## 2026-12-29 10:00 CET — a wide cell helper checks within its budget

**What I did**

Issue #3293: `knob world turn = Cmd.perform λ_ → Ref.update world turn` over a `Ref` of a record of
32 fields reached the ownership budget, and so did the Ball machine's `knob`. I counted the walk's units
by the return address of each charge, in a Debug beni whose budget was raised, at 8 to 512 fields. The walk
grew as n³ to n⁴, and four loops caused it:

1. `flowStored` escaped the uses' arguments and captures again for each of the n renewal sources. It
   escapes them once for each use now.
2. `finishProbes` compared each later read with every atom of a probe. It indexes the probe's contents
   as `finishDemands` indexes a write's.
3. The n supplies of the record's slots, judged against a later read of the renewed record, were walked
   n² each. The floor took in the base of the supply's own answer root, which the judgment skips
   (`skip_answer`). A floor now also keeps what it holds without its sole answer base, and a pair reads
   that part.
4. The root cause: at the callee's wide location (`Ref.update`'s `a`), each of the caller's n slots read
   all n entries of `turn`'s answer. A callee that does not cast cannot take a value at a type variable
   apart, so the slot now reads the entries at its own part (`answer_exact`, `ownAnswerDi`). A run read
   like this depends on the caller's location, so it is not shared (`part_read`). The safety check
   `checkSharedRun` found this in `core/`.

Units at 24/32/64/128/256 fields: 1.31M/2.97M/22.5M/175.9M (master, no budget) became
0.053M/0.071M/0.153M/0.404M/1.196M. 384 fields are still a limit: what is left is quadratic. I added
kernel §8's dated bullet and a §3.4 note, a perf scenario at 256 fields, an `ownership/` golden, a dead
page and a live page.

**What I learned**

- On the Ball machine, the limit hid two refusals that #3288 already files (Main 50 and 54). Removing the
  limit does not lower the count of refusals: it shows them. Machine 159:35 also clears. A copy whose
  `simulate` reads a snapshot after its write is still refused at the write.
- The gates found the first form of item 4 too wide. In a non-regular type (`SanitiserNeedLevel`), one place
  of a cycle's deep level stands for every level, so reading at a part lost a refusal ("one value at two
  places"). An answer with an entry at a folded label is now read whole. To skip the filter only there was
  not enough: `part_read` stopped the GPU modules of `browser-base` from sharing runs, and they reached
  their limit. A run is now shared unless an entry has a part below the callee's location. The gates also
  closed a precision gap (`SanitiserPassedTupleRowApart`).
- A `browser-inline` page of 160 fields that calls `Ref.update` with `{ w | … }` hits #3288. A turn that
  builds the whole record does not.
- Counting units by `@returnAddress()` and `addr2line` found each blow-up faster than callgrind did.
