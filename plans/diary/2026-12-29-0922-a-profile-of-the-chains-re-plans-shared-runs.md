## 2026-12-29 09:22 CET — A profile of the chains re-plans shared runs

**What I did.** Lane plan428 (#3298, #3313). Slice 3's first group had stopped at a wall: its
segment reader was slower than the flat one. So I profiled master `e7fe2706b1` on the five chain
forms at 32, 64 and 128 lines. I used a throwaway ReleaseFast build that counts units and time
stamps by caller and by kind of work, with no budget, so 128 lines runs to its end. I measured a
build with no segments against master for #3323. I ran two throwaway prototypes: a kept list of a
closure's atoms (the closure path), and a count of how many meetings are one field rule. I wrote
the findings as a dated amendment of kernel §8.1 and as two new sections of
`plans/shared-runs-readers.md` (the profile table and a new slice order). I opened #3329, #3330 and
#3331 for the new slices. Docs only.

**What I learned.**
- The Result chains' quadratic term is not in one group of readers. The producers count 72% of
  the units and 74% of the time. Each line calls `meetRun` about 80 times over the O(j) history.
  The later-read test is 13%.
- Each name of the history has a context of its own, because `meetArms` keeps the first and the
  last arm it was met with as an interned `both` context. So `Frame.ctxs` grows as 3n², and so do the segments'
  context lists (1.3 M entries at 128 lines). §8.1's interned context maps cost O(j) for each line,
  and no sharing of segments changes that. But 99.9% of the meetings are one rule of two fields
  (the first arm stays, the last arm becomes the join's arm). So arm contexts as fields make a
  meeting a transform like a via fill and a via2, with no images.
- The `Maybe.map` chain has a cubic term, the closure path. Neither a key by (value, write context)
  nor an exact "read no arm" key gave one hit. A walk of all arms that is filtered at the test was
  not the same answer: the build's check of core failed.
- Segments cost 4–20% of the time and about 10% of the memory on the chains today.
- The bar needs a factor of about 20, not a constant cost for each line. O(n²) atoms read once for
  each line is about 160 000 at 200 lines.
