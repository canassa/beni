## 2026-12-10 12:18 CET — merge the todo page's rules into the v3 branch

**What I did**

- Took `own3-int266` (master merged into v3, and the rules that make v3 accept the todo page:
  fact 4, record slots of a command's message, #2839, #2840) and made it land.
- `own2/rules_test` failed twice on #2839's change to the place graph: `Groups.zig` was 14 lines
  over its target, and it searched its open schema endpoints with `mem.indexOfScalar` on `u32`.
  The alias expansion (`applied`, with its memo) and the schema endpoint's plan reading moved to a
  new file, `own2/Applied.zig` (layer 12); the open endpoints are a `stamped.Column`, as `open` is
  for store roots. The rule and the target did not change. v2 is unchanged: only v3 sets
  `Input.graph`.
- Merged `ownership-v2-design-review` (#2841, #2837, the speed work, the derived-method facts).
  Conflicts: `useSettled`'s switch (B's `Settled` with A's `decoded`), the kernel header (both
  sides' clauses), `ownership-v2-known.txt` (both sides' lines).
- One semantic join: #2841 names a supply's `fresh` sources at finish, with every escape of the
  body; #2840's `decoded` sources carry an escape bit (`p`) too, and were kept from the walk.
  `supplyOf` now names them at finish as well, and its safety check covers both. Kernel §4.2
  amended.
- The reviewer's one finding: `heldLost`'s memo was keyed without the function whose supply it
  reads, and `answerOfParam` reads another function of the holder as a copy of the use with
  another `fnc`. The key now has the function. No program was found that the old key made unsafe.
- Merged master again (Steer on `browser-inline`, a release fold fix).

**Evidence**

- `zig build gates` exit 0 on the merge and again on the final head.
- v3 dumps of every ownership root, the v3 head against the final head: 8 demands refused to
  accepted, none the other way. The todo page's entry; `run/SchemaTypeConstructorArgument` (2);
  `run/SanitiserNeedComparison` (moves to its caller, still refused there); `writes/StatsConstructors`
  (3) and `writes/StatsLists` (1), which `own3-int266` already accepted before this merge, and
  whose pages make no message at run time. The todo and chat pages are accepted with no refusal.
- Ledger of the real roots: 1 606 demands, refused 43 to 42 (the todo page).
- A release build of a dead local function over a parameter works on the merge and fails on the
  v3 head (#2811).
- Sweeps under the oracle, `--mode=both`, on the final head: 506 `browser/inline` pages (466
  SAME, 39 REFUSED, 1 PLAINFAIL: `TodoPage`, whose sources are elsewhere), `handed-back` (2 592
  REFUSED), `function-values` (374 SAME, 1 586 REFUSED), `dicts` (971 SAME, 6 193 REFUSED): no
  TRAP, DIFF, SHTRAP or SHDIFF.
- One adversarial reviewer: nothing dropped by the merge, no unsafe program found (decoded
  supplies that escape later, held functions with supply escapes, decoded Http answers at two
  places of a message, pages in the todo page's style).

**What I learned**

- `timeout` puts its command in a process group of its own, so killing the group of a `setsid`
  shell that runs `timeout node …` leaves the node running: its results went into a file I had
  renamed. Use `timeout --foreground` inside such a group.
- A rule that moves a fact to publication (#2841) has to name every source kind that carries
  that fact: a new kind (`decoded`) added on another branch does not get it by itself.
