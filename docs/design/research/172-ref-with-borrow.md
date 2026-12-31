# Research report 172: `Ref.with`, the borrow — what it changes, counted

*2026-12-29, for #981. The owner's decision of the same day: `Ref.get` is replaced by a borrow
`Ref.with : Ref a, (a → b) → b` whose answer may hold no part of the cell's contents. The functions
of `with`, `update` and `modify` may not touch the same cell. `make`, `set`, `update` and `modify`
stay. The cell loan rule of #3311 is declined. The contract this report measures is
[`ownership-kernel.md`](../ownership-kernel.md) §13 item 14 and §14 (amended 2026-12-29); the slices
are [`plans/ref-with.md`](../../../plans/ref-with.md).*

## 1. What the decision buys

Today a value taken out of a cell with `Ref.get` is a loan: a second holder of the contents, outside the
cell. So the checker follows every cell from call to call (kernel §13 items 3 to 13: renewals,
versions, shares, the replay of a callee's moments, the writers and readers of other fibers, the switch
points), and where it loses the handle it refuses each write of the contents. A closure that writes a
cell it captured and goes to the page, a command or a fiber is refused (item 11, *any other holder*):
the Ball machine's eleven refusals (#2589, #3288, #3290).

With `with` there is no loan. Outside the function that a `Ref` operation hands the contents, nothing
holds them (kernel §13 item 14, the invariant (I)). A write of the contents is made only in `update`'s
or `modify`'s function, on its own parameter, and is judged there. Where the handle goes does not
matter. So the refusals of an escaping closure have nothing left to protect, and the code that follows a
cell can go (slice R4).

The rest of this report is what it costs: which programs must change, and how.

## 2. Method

A throwaway instrumentation of the ownership checker (never committed) printed, for every call of a
`Ref` operation in every module the checker walks, the position, the operation and what the type of the
contents may hold (`Place.Holds`: list, dict, record, handle, closure, opaque, type variable). For a
`Ref.get` it also printed the chain of the result's consumers up the BIR, each with what its own result
may hold, through bindings to every use of the bound name. It ran over every root of the tree that names
a `Ref` operation (the corpus, `bench/`), with the platform each directory is built for: 373 roots
checked, 66 not (sweep fault directories and others that do not build alone). A Node script classified
each site from that output. A second run printed `dump --stage=ownership` for the same roots, to see
which refusals of today come from the cell rules. A third script read the text of the functions handed
to `update` and `modify` for the calls they make. The classes are a heuristic over BIR, not a checker
verdict: eight sites of each class were read by hand, and the misses found (an unused
`_ = Ref.get c`, a chain through `Dict.get`) were fixed in the script before the counts below.

The tree is `master` at 09468286e3.

| where | `.beni` files | `Ref.get` in the text |
|---|---:|---:|
| `tests/` | 428 | 2 327 |
| `bench/` | 19 | 39 |
| `examples/` | 2 | 3 |
| `core/` (doc comments) | 2 | 2 |
| `platforms/`, the playground's samples | 0 | 0 |

No code of core or of a platform uses `Ref`. The checker's run typed 2 130 `Ref.get` calls in 351 roots.
What their contents may hold: a list 1 805, a list and a record 124, a record 75, a scalar 74, a closure
20, a list and a handle 10, others 22.

## 3. No re-entry: the function is pure

The decision says that the function may not touch the same cell. Two ways to prove that were open.

- **Purity.** The function may be neither `impure` nor suspend. The effect checker infers both bits
  for every function already; `pure` is demanded where `sync` is today
  (`transparent-effects-proposal.md` §15). Every `Ref` operation is `impure`, so a pure function calls
  none, of this cell or another. It reaches no switch point (kernel §13 item 12: an impure call can run
  other fibers, `Task.fromHost`), so no other fiber runs while it holds the contents. And it stores
  nothing anywhere: what it was handed can leave it only through its answer, so the answer rule (B) and
  the store rules (S) and (L) are the whole proof. Effect's `Ref.update` takes a plain function, which cannot run an effect
  (§17.2 of the effects proposal).
- **A test of cells.** The function may be impure, and the checker proves that no call in it reaches
  the cell. That needs two things. First, to tell this cell from the cells the function can reach. Under
  item 14 a handle can go anywhere, so two handles of one type are apart only where one of them was made
  in the function, or where the apart-arguments rule covers both, which a handle read out of a list or a
  record does not have. Second, to know that no impure call runs another fiber that holds the handle,
  which is item 12's machinery, the part the decision removes.

What the tree does in these functions today:

| functions handed to `update` or `modify` | count |
|---|---:|
| calls of either | 1 401 |
| a lambda that calls nothing impure | 1 223 |
| a lambda that calls another `Ref` operation | 17 |
| a lambda that calls `Task.yieldNow` (`check/bad/RefUpdateSuspends`, refused already) or `Task.fromHost` | 2 |
| a lambda whose text names `Log.` (all six are false alarms of the scan: the name is on a line below the lambda) | 6 |
| a name or a partial application (most are a function parameter of a wrapper, whose demand travels to its callers) | 153 |

The 17 that call another `Ref` operation are in tests that probe re-entry (`check/good/RefUpdateImpure`,
`run/RefModify`'s update that writes its own cell, `run/CellClosureReadsRenewed` and its live twin,
`tests/pending/check/bad/inline/RefReentrant`, …). No example, no playground sample and no code of core or
a platform has one. The scan reads a lambda's text, so impurity reached through a helper it calls is not
seen, and the 153 functions passed by name are not classified: the counts are lower bounds, and R1's
pull request gives the effect checker's exact ones. A function passed by name is mostly a wrapper's
function parameter; the `pure` demand travels to the wrapper's callers, as `sync` does, and so does
(B) (kernel item 14, *(B)*). **Recommendation: purity** (`impure_callback`). A test of cells would buy the 17
test programs at the cost of a new analysis that cannot see apart most handles once they are shared.
*Amended 2026-12-29 (the owner, approving #3342):* **calls into core `Debug` are allowed** in these
functions. `Debug.log` is `impure`, but it reaches no cell and runs no fiber, and `--release` refuses a
build that reaches `Debug`; so (P) is "pure, except calls into `Debug`", carried by a second effect
bit, `effectful` (`transparent-effects-proposal.md` §15.1, amended). The re-count under the amended
rule, by a new scan of the tree at this branch's base (every `Ref.update` and `Ref.modify` call, the
lambda's body read to the end of its indentation, comments dropped; for a function passed by name, the
declaration it names, in each of the 21 files that use both `Ref.update` or `Ref.modify` and `Debug`;
one file imports `Debug` unqualified, a Zig test): **no function handed to `update` or `modify` calls
`Debug`**, so the amendment changes no verdict. The 14 roots of §4 (c) stay 14, the 5 accepted today
stay 5, and each of them is impure through another `Ref` operation (12) or a `Task` operation (2), never
through `Debug`. The amendment keeps `Debug.log` available, the corpus's instrument for evaluation order,
for the fixtures R1 to R3 write. A `with` whose function prints or sends (`Ref.with r λxs → List.each xs Node.print`) is
refused as well; it reads the contents first, a copy or a mapped list, and prints outside.

## 4. The three questions

### (a) A restricted `Ref.get` for contents with nothing writable

A `get` kept for contents that hold no list, record, dictionary, opaque value or type variable (a
scalar, a handle or a closure) would keep **95 of the 2 130 sites** (4.5 %): 75 of a scalar or a handle,
20 of a closure. In the examples it keeps 1 of 3 (`Ref.get room.next`, an `Int`).

**Recommendation: no restricted `get`.** `Ref.with r identity` is the same read, and the rule (B)
accepts it for exactly those contents. A closure of the contents is accepted as a part-free answer, and what
it holds or answers is `outside` to the caller (kernel item 14, *A part*): it can be called, not written
through or stored. A restricted `get` is a second way to read, and a second refusal
that depends on the type at the call (and refuses at every type variable, so generic code cannot use it
either). The cost is a longer spelling at 95 sites.

### (b) The migration

Each of the 2 130 sites, by what its consumers do with the contents:

| class | what the site does | sites | rewrite |
|---|---|---:|---|
| R, direct | a call or a field read whose result holds nothing writable takes the contents (`ints (Ref.get r)`, `List.length (Ref.get r)`, `(Ref.get r).n`) | 1 256 | `Ref.with r ints`, `Ref.with r λs → s.n` |
| R, bound | the same, through a name (`xs = Ref.get r` and then reads) | 182 | the reads move into the function |
| B | a value built new from them (`List.map`, `List.filter`, `List.copy`, a `String` function) | 136 (103 direct) | `Ref.with r λxs → List.map xs f` |
| P | contents with nothing writable | 95 | `Ref.with r identity` |
| W | the contents written in place through the loan (`List.push (Ref.get r) 9`) | 145 | `Ref.update` where the write is stored back, else a copy |
| S | the contents stored in another cell, a queue, a `Deferred` or a fiber's answer | 160 | a copy, or a take (`Ref.modify r λxs → ( xs, [] )`) where the cell gives them up |
| K | kept: answered, captured by a closure, taken apart into names, put in a tuple or a record | 156 | a copy, a take, or the work moved into the function |

An R or B site is classed by what its consumers' results hold, not by their purity: 14 direct sites (4 R,
10 B) reach an impure call before the value holds nothing writable (`Node.printLines (Ref.get r)`), and
need a copy. So 1 440 sites (68 %) rewrite with no thought (R direct, B direct, P), 215 (10 %) need their
reads moved into the function, and 475 (22 %) need a copy, a take or a new shape. Of the 461 W, S and K
sites, **172 sites in 45 roots are accepted today with no copy**: the loan rule proves that nothing writes the cell while they
keep it. The borrow cannot see that, so those programs must copy. This is the precision the decision
gives up for the deletion of §13's machinery; no root among the 45 is outside the corpus (none is an
example, a playground sample or a platform).

*Note, 2026-12-30 (slice R3, #3340):* the count as built is larger. After the scripted rewrite, a second
script (`fixloop`, in the R3 branch only) put a copy at each site that (B) refused in a root master
accepts, from the type of the contents: **252 sites in 85 roots**, against the 172 in 45 above. By the
shape of the copy: 180 sites in 56 roots `List.copy`; 21 in 15 a `List.copy` of one field; 13 in 8 a
record built new around copied fields; 12 in 8 `Record.copy`; 12 in 4 a tuple built new; 11 in 9
`List.map` over the elements (a list of records); 3 in 3 `Dict.map`. The sites were not classed W, S or
K one by one. Two causes of the gap: the loan rule accepted more `identity` reads of a cell
of lists than §4 (b) classed as W, S or K (a value bound and then only read later counts as kept), and
(B) refuses through a callback that keeps an element whole (`List.map ps Record.copy` of records that
hold a list). And two examples need a change, which §4 (b) did not expect (`examples/chat/server`,
`examples/todo/server`): chat's sockets needed the amendment of §13 item 14 of the same day (a host value is no part,
#3360), and todo's `list` copies its records.

**Recommendation: a scripted rewrite, not `beni fmt --migrate-ref-get`.** The right rewrite of a site
depends on the type of the contents (P or not) and on the purity of its consumers, which a formatter
does not know: `beni fmt` works on one file's syntax. And 2 366 of the 2 371 uses are this repository's
own tests and benchmarks, which a one-off change covers; beni has no users to migrate. Slice R3 runs a
script, driven by the instrumented checker's positions and types, over the 1 440 mechanical sites, and
the rest are edited by hand with `borrow_escapes`' fix as the guide. 289 of the 461 W, S and K sites are
in roots refused today; where such a root is a live twin whose hazard is the loan itself (below), the
edit is a decision about the fixture, not a rewrite.

### (c) Which fixtures change verdict

Of the 373 roots, 189 are refused today in at least one line. 117 of them have refusals from the cell
rules: 1 109 lines, 684 of them a write of a cell's contents (`◆`: `later-use` 446, `unknown` 97,
`disjoint` 88, `element` 28, `escaped` 25) and 425 a cell rule's detail (a closure that writes a cell it
captured and goes where the checker does not follow it, a writer fiber, a park, a callee's moments).

- **Refused only by the cell rules or by a write of a `Ref.get` loan: 93 roots.** 68 are live twins (a `Live` or `.live` name): they
  were written to keep a part of the contents where a write happens. Under item 14 a twin is refused by
  (B), (S) or (L) once it is written with `with`, or deleted where its hazard (a loan across a park, a
  writer fiber, a version) cannot be written at all; R3 and R4 say which for each. 25 are not twins, and
  are expected to be accepted: among them `check/bad/inline/RefUpdateShared` and `RefConstructShared`
  (#981's two), `run/LoanAtSuspendingCall`, `run/LoanStoredInCell`,
  `run/CellSendStoredWriterParks`, `run/SanitiserCellLoanKeptApart` and two `bench/ownership-sweeps`
  programs. Not all 25 will be: `run/CellStoresTwice` stores `( n, n )`, which rule (L) refuses; R3
  lists each with its new verdict.
- **Refused also by other rules: 96 roots.** Their cell lines go; their other lines are unchanged by the
  decision. `browser/tea/BallMachine` is one: its `call` refusals (the closures in `Machine.make`'s
  record, kernel item 11, and the three through `Task.spawnIn`) go, and its `disjoint`, `supply` and
  `later-use` lines on list writes stay (#3315, #3316, #3293 are about those).
- **Accepted today, refused by item 14 unless edited:** the 14 roots with an impure function in
  `update` or `modify` (§3; unchanged by the owner's amendment allowing `Debug`, as none of them calls
  it), 5 of them accepted today (`check/good/RefUpdateImpure`, `run/RefModify`,
  `run/CellClosureReadsRenewed`, `run/CellRunReadsWrittenFresh`,
  `browser/inline/CellRunWithinWritesAfter`); *amended 2026-12-29 (slice R1, #3338): the checker
  finds 16 roots, 7 of them accepted today: also `run/CellSinkReads` (a `Log.info`) and
  `browser/tea/BallMachine` (`Physics.clock`), whose impure calls the text scan did not see, and both
  are edited to do that work outside the function; `run/LogSpanLabel`, refused too, was a false alarm
  (`Log.logfmt` classed impure), fixed by #3346 before R1;* 151 stores in 45 roots of a value that the frame reads after or a caller
  holds (rule (S), by a scan of the text: a name read later in the declaration, 130; a parameter, 21; a lower
  bound, since the scan sees no top-level value, no field of a parameter and no stored result of
  `Deferred.wait` or `Task.join`, whose contents are `outside` and need a copy to be stored), for
  example `run/CellCaptureFreshThroughHolder`'s `Ref.set r l` followed by `l`; and the 172 kept sites of
  (b); and the stores that rule (L) refuses (`( xs, xs )`, `{ s | a = s.b }`), not counted here, which R3
  lists. Each becomes accepted again with the copy the message names. *Amended 2026-12-30 (slice R2,
  #3339): rule (B)'s pair half, as built, refuses 2 roots accepted today that the counts above
  missed, `run/FoldEmptyAccAnswered` (`Ref.modify (Ref.make []) λo → ( o, o )`) and
  `run/CellCaptureFreshThroughHolder` (`( l, l )` of a list the function made): both now answer
  `( o, [] )` and `( l, List.copy l )`, and the two forms are cases of
  `check/bad/inline/RefWithKeepsContents`. Seven live twins and `ownership/LoanNames` gain
  `borrow_escapes` lines beside the refusals they had, none lost. The todo server's `made`, a record of
  scalars, is a record line, which a `node` build does not stop on.*

**The programs that are not tests.**

- `examples/todo/server`: three new refusals, each with a one-word fix. `Ref.make Api.empty` stores a
  top-level record (rule (S): `Record.copy` of it, with `List.copy` of its list). `Ref.modify store λs →
  … ( made, { todos = [ …List.copy s.todos, made ], … } )` answers `made`, which the cell now holds (rule
  (B): answer `Record.copy made`). `change`'s `changed` is stored by the function and read after the call
  (rule (S): store a copy). Its `List.copy`s inside the functions are no longer needed: the function owns
  what it is handed.
- `examples/chat/server`: no new refusal. `Ref.update room.members λmembers → [ …List.copy members, … ]`
  no longer needs its copy.
- A page that keeps its model in a cell and renders rows from it would copy the rows at each render:
  a view built inside `with` may hold no part of the contents. A TEA program's model is no cell (the
  runtime hands `view` the model), so no page of the corpus does this; a page that did would pay rule
  8's cost, to be measured against Solid where one appears.
- The Ball machine (#3290's `browser/inline/BallMachine`): the ten refusals of its closures that the draft
  pins under #2589 and #3288 (Machine 43 to 58 and 159, Main 34) go. Its frame already sends a deep snapshot of the world; under item 14 the
  snapshot is made inside `Ref.with`.

## 5. The store is a move

The decision's goal, no holder of the contents outside the cell, is kept at the way in as well as at the
way out: what `make`, `set` and `update`'s function store must have no other holder (rule (S)), and hold
each cell once (rule (L)). Without (S) a store of a list that the frame keeps would put a second holder
outside the cell from the start, and a later `update` anywhere would change it. Without (L) a
`{ s | a = s.b }` would give `update`'s function a parameter whose two fields are one list. Both rules
are §5's write rule and §4.4's `linear`, read at the store; neither follows the cell.

(S) refuses programs that are accepted today: a store of a value that is read after, of a top-level value,
or by a closure that stores a capture and can run again. The last is a real hazard under in-place writes:
`reset = λ⊤ → Ref.set model initial`, run twice with an `update` between, stores the second time the list
the update changed. The counts are in §4 (c).

## 6. A throw in `update`

`update`'s function can throw (a stack overflow) after it wrote the contents in place and before the
store. Plain code would leave the old contents in the cell; in place, the cell holds what the function
had done so far, and code that runs after the throw (`Task.onDefect`, finalisers, a sink) can read it.
Kernel item 12 refuses such writes where that code can be seen. Under item 14 no rule can see it once
the handle can go anywhere, so the lowering takes the contents out of the cell for the run and leaves a
sentinel there; a `Ref` operation that finds it is a defect (`backend.md` §4, *`Ref.with` is its
function's body*). The cost is one store per `update` and `modify` and one comparison per read. It is measured
in slice R2. The store is made in every update, not only in one whose function writes in place: then it
also turns a re-entry that a wrong trusted word let through into a defect.

## 7. Not measured here

- The time the ownership checker saves once R4 deletes the cell machinery; R4 measures it.
- Whether item 13 (a callee's paths) serves any program but a cell's; R4 measures it before it deletes.
- `Ref.Locked` (research 48's `SynchronizedRef` row) is not built and needs its own design under item 14.
