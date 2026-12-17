## 2026-12-17 02:33 CET — own3: a callee's cells as moments, replayed by the caller

**What I did** (#3005, the owner's order of 2026-12-16; #3002).
Rebuilt kernel §13 items 11–12's account of what a caller learns about a
cell a callee holds while the call runs. Before, two snapshots (entry,
exit) and one side fact per hole: `flag_q`, `flag_p`, `Src.parked`, the
version during the call, `within_renews`, the two-version pass. Now a
contract publishes, per handle of a parameter or capture, one *moment* per
kind of point where the caller's code can run (park, run of a function
location, fork), each the join over every event of that kind of what the
cell holds there (`held`, with `stale` and `renamed`), what is written
after (`after`), the locations written before (`wrote`) and the kinds that
can come before (`pre`); plus one park of no handle after a run or a fork.
The caller plays them (`playParks`, `playRunBegin`, `readsWritten`) and a
frame that plays a moment on its own parameter composes it into its own.
Spec first (§13 item 11, amendment of 2026-12-16, (A)–(F)); one
adversarial spec reviewer (8 findings, all fixed in the text before code);
built, cross-checked against the old binary fixture by fixture, then the
old mechanism deleted (19 functions, two flags, `Src.parked`,
`within_renews`, `Demand.parks`); one adversarial code reviewer (one
unsound, one precision regression; both fixed, each with its programs).

**What I learned**
- The cross-check could not run both mechanisms in one walk: both move the
  same versions. It ran binary against binary, fixture by fixture and
  program by program, which is what "every call where they disagree"
  needed anyway.
- Plays must take no time of their own. Each time bump moved the call's
  own reads after its own writes and refused safe programs through
  `Fn.free`, the answer, or a fold's literal. The order inside the call is
  the moments'; writes before a moment are judged where they are read
  (`readsWritten`), not as demands.
- The renamed exemption (a written value stored back is the new value) is
  per cell and per play only: the frame's own moments must see every
  write, since its caller can hold the written value in a cell the frame
  cannot tell apart (the code reviewer's wrapper fault).
- An `after` write is a demand only where the caller's code could have
  kept the value at the moment; otherwise the answer of the callee is
  refused against it.
- The evidence runs found three more after the code review, each fixed
  with its programs: a function value's park (a holder that runs it plays
  no moment, so what it held at the park must escape as the old parked
  sources did: `hq-spr`'s `v3-viaFnValue`), the cell's value after the plays
  (what the last play left, not the join, or a writer's renamed list is
  read again: 16 `ford` dead twins), and a play's own-only state on the
  frame's parameter made a renewal in a wrapper's contract.
- Verdicts: no real root changed (v3 dumps of 3 421 roots, ledger equal);
  #3002's 357 run-then-renew programs accepted and SAME in place.
- Evidence on the final head: v3 dumps of 3 421 roots (33 test roots
  changed, every dead twin only in counts of accepted lines); the ledger
  1 685 demands, 1 653 accepted, 32 refused before and after; `rtr` 510
  renew-then-run lives refused, 357 + 42 run-then-renew programs newly
  accepted; HQ's `sp` 2 000 repaired programs SAME; GZ's `ford*` 15 114
  programs, none newly refused, 48 dead twins newly accepted; the code
  reviewer's 9 070 programs, none newly refused; 597 newly accepted
  programs SAME in place; 769 `browser/inline` pages, 0 TRAP or DIFF;
  `dicts` (7 164) and `folds-callbacks` (30 300) verdicts unchanged.
