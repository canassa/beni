## 2026-12-27 05:00 CET — A view of one hole is a unit, and emit is linear in arms

**What I did**

- #3248: `view n = <>{boxed n Set}</>` stopped at load with a `TypeError`. The page mounted the
  helper's top element as its one node, so `querySelectorAll("*")` did not list it, but the walk
  had numbered it as element 0. Every element the page named was the next one. A `view` of one
  markup hole is now a unit at the mount node, as an arm or a row of one hole already was
  (`unitTop`): every element at its top level is numbered and listed. This also fixes a fragment
  of one eager `when`, of a helper of a helper, of a helper whose element holds a `For`, and of
  another module's root. `<>{pair}</>`, a helper of two elements, compiles now; it was refused
  as several top-level nodes. Another module's root at a unit's top level is placed as an element
  is.
- `Page.checkNumbering`: a safe build checks that each place the walk gives is the element's index
  in document order in the list the mount reads, and that every place code refers to is one of
  them. It runs for each page and each piece.
- A piece whose body is `<>{helper x}</>` made the base compiler panic in `walk`. It is now the
  existing limit "writes another module's markup as pieces when it is one element".
- #3250 and #3251, one cause: `Preparation.context` asked every write and every context of a
  binding function, for each context, which child contexts start at which write, which values
  each declaration writes and which `let`s each event keeps. With n arms that is n × n × n.
  `Preparation.index` gathers those facts once per function. The output is byte for byte the same
  (checked on each scale page and on blindTD's pairs). ReleaseFast, azathoth: 800 logging arms
  8.4 s → 0.21 s; blindTD's 800 `For`s in hidden arms 3.5 s → 0.45 s; 1 000 helpers with a kept
  `let` 2.2 s → 0.20 s. Three `test-perf` scenarios.
- #3252: `clock.mjs` sets span times aside on every line, not only on `logfmt` lines.

**What I learned**

- The arms' cost was not in `guardGroups`, where the code reader looked first. Callgrind put 95%
  of the instructions in one recursive function. `perf` does not open events on azathoth, but
  `nix shell nixpkgs#valgrind` works and is enough at these sizes.
- blindTA's slow pages (#3240's family) are not this cause. Their 380 000 hole facts for a page of
  489 lines come from the write-set pass's facts per call path, and the emitter's work after the
  pass (`buildDirect`, `DirectLists.editsOf`, the `where` strings) only follows that count.
