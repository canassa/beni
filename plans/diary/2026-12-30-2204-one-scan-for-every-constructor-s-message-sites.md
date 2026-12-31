## 2026-12-30 22:04 CET — one scan for every constructor's message sites

**What I did.** #3416. `Check.Mod.publishMsgFacts` called `ctorSites` once for each constructor of
each `pub` type, and each call allocated a bit set and scanned every instruction of the module. Now
one scan (`allCtorSites`) fills an accumulator for each constructor of `Bir.ctors`, in instruction
order, and `ctorSites` (still used by `cmdBuilt`) reads the same two helpers (`notBare`,
`ctorSiteAt`), so the two cannot drift. test-perf's *interface writing per constructor*, LLVM
ReleaseFast: 484.6 M / 1773.6 M instructions, ratio 3.65, before; 70.3 M / 121.3 M, ratio 1.72,
after (bound 2.5).

**What I learned.**
- The published facts keep their order because both scans read the instructions in the same
  order; a constructor's lists are appended in instruction order either way.
