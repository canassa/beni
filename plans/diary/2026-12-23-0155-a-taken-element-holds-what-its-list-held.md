## 2026-12-23 01:55 CET — A taken element holds what its list's element held

**What I did.** I fixed #3100 in the ownership checker v3. A `taken` row's answer (the element that
`List.traverseAt` hands a loop) got entries of kind `taken`. Five tests in a frame skipped their run:
`rootLeaves`, `rootReach`, `runEntries`, `runsReach` and `entryReaches`. So the element was apart from
every cell, and two kinds of program checked when they must not:

- an element that holds the written list, stored into that list: `List.set b 0 (takeAt [ Node b ] 0)`.
  In place, `b` holds itself;
- a write of the element while another holder of it is read after: `t = takeAt [ x ] 0`, then a push onto
  `t`, then a read of `x`.

The tests now read the run, but not the atoms of the list argument's own root. The row's obligation (the
body reads its list only through the row, once per position) covers those atoms. Kernel §6 rule 10 has a
new paragraph about this, and §4.3 has a sentence. I added `run/` twins
(`TakenHoldsWritten`, `TakenWrittenHeld` and their safe twins) and the generator
`bench/ownership-sweeps/taken-holds.mjs`.

**Reach.** No user program reached the hole. I wrote 154 probes through core's walked functions
(`List.foldl`, `map`, `filter`, `update`, `Dict.values`, `foldl`, `map` and others). Every live probe was
refused before the fix, and every dead twin gave the same output. The only frames that call a `taken`
row are core's loops, and in each one the list is a parameter. A caller reads their contracts, and
`atomSrcs` always walked the run.

**Evidence.** On the base, `taken-holds.mjs` (1 376 programs) had 172 TRAP, all of them `taken` live
programs. With the fix: 688 REFUSED live and 688 SAME dead. The v3 dumps over the 3 497 roots changed
only in the two new live twins. `ownership/core/TakenTree` changes six writes from accepted to refused.
Five are unsafe (`cyc4`, `letBound`, `choice`, `spreadSet`, and `pushed` when `a` is empty). One is a
precision cost (`viewed`: the rest view holds only `Node []`), which v1 refused too. The ledger did not
change: 1 686 demands, 1 653 accepted.

**What I learned.** Each atom in a run is already flattened: a literal's item `Node b` puts `b`'s own
atoms in the run, not the literal's entry. So a rule such as "skip the first names, follow the names
below them" cannot tell the list's cells apart from another holder's cells. The root that the cells were
read through is the one fact that tells them apart. That works because the frame's parameters are apart.
