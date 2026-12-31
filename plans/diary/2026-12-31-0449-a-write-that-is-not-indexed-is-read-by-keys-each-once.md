## 2026-12-31 04:49 CET — a write that is not indexed is read by keys, each once

**What I did.** Fixed #3450: a safe beni panicked in `checkRootKept`, the
check of kernel §8.1 rule D for a later read of a root by its kept atoms.
The write had 14 atoms over 4 keys (not indexed: at most 32), the kept list
25 atoms, 5 keys of them with an entry not old for the write. With 4 or more
such keys, `keptReaches` looked the write up atom by atom, and its guard
compared `min(keys, atoms)` lookups with the kept atoms, though that branch
looks up every atom of the write; and it tested a key's entries once for each
atom of the write of that key. 126 units against the walk's 40. A write that
is not indexed is now read by the kept keys (`keptByKey`, which counts at
most twice the walk), or by its own keys, sorted, each looked up once
(`keptByWrite`), where that counts fewer units than the kept keys are. An
old or dead atom of an answer's base counts no unit, as in the scan. Kernel
§8 amended. Fixture `run/RootKeptBoundLive` (a pin of six true refusals:
master's safe beni crashes on it).

The adversarial review found a panic that only the branch had: the base
entries of an answer of another arm tested the answer again for each atom
of its base (56 units against 22). The bases are now read apart, by their
answers, once each (`keptBases`); fixture `ownership/RootKeptBases`.

**What I learned.** The program of the issue is a live one (it reads `r0`
at the end), but its variant without that read is a false refusal of the
three-locals arms chain (#3443), the next item of this lane. An index that
makes a test cheaper must keep the walk's own order of tests: the walk
tests an answer before its base, and the index had flattened the two.
