# The ownership checker: the soundness kernel

*Normative for `src/own/`, 2026-11-12; §6.4, §6.8, §6.11 to §6.13 and §8 revised 2026-11-13 (research
report 120); §6.12 and §6.13 revised again the same day (research report 123); §4.1, §6.2, §6.8 and
§6.13 revised again the same day (research report 167); §6.8, §6.9 and §8 revised again the same day
(research report 169); §5, §6.9, §6.11, §8 and §9 revised and §6.14 added the same day (research report
129); §8 revised 2026-11-14 (research report 130); §6.14 and §8 revised again the same day (research
report 131); §5, §5.3, §6.12, §6.14, §8 and §9 revised again the same day (research report 134); §6 rule 9 and §8
revised 2026-11-15 (research report 141). §0 revised and §11 added the same day (research report 142); §5, §6 rule 2 and
§11 revised again the same day (research report 144); §4.4, §6 rule 13 and §8 revised again the same day
(research report 143). §3.4 added, §6 rule 10, §8 and §9 revised 2026-11-16 (research report 146); §3.4, §6 rules 4 to 6, §9 and §11 revised again the same day (research report 147); §3.4, §4.1, §5, §6 rules 10 and 12, §9 and §11 revised again the same day (research report 148); §3.4, §6 rule 10 and §9 revised again the same day (research report 150); §3.4, §6 rules 10 and 11 and §9 revised 2026-11-17 (research report 151); §6 rules 3 and 10 and §11 revised again the same day (research report 153); §4.4, §5, §6 rules 1 and 10 revised again the same day (research report 154); §4.4, §6 rule 10 and §9 revised 2026-11-18 (research report 156); §4.4, §6 rule 10 and §9 revised again the same day (research report 157); §3.1, §3.4, §4.1 and §4.4 revised again the same day (research report 158); §4.4, §6 rules 10 and 13 and §8 revised again the same day (research report 159); §4.3, §6 rule 10 and §7 revised 2026-12-25 (the owner's decision: a platform's ownership words are trusted, whatever its body reaches). §12 added 2026-11-19 (research report 160), and revised the same day (research reports 161 and 163). §6 rule 10, §7 and §9 revised again the same day (research report 162). §6 rule 10, §7, §9 and §12 revised again the same day (research report 164). §13 added 2026-11-20, and §0, §4.2 and §6 rules 8 and 11 revised (research report 165, slices 1 to 3); §13 items 4, 8 and 10 revised and item 11 added the same day (research report 165, slice 4); §13 item 11 revised again the same day (#2586); §0 and §13 items 10 and 12 the same day (#2581); §4.1, §6 rule 2, §11 item 5 and §13 the same day (#2583, #2588); §6 rule 11 and §9 revised 2026-11-22 (#2601); §13 items 3 and 5 the same day (blind round BN); §13 item 5 again and item 13 added the same day (blind round BN's undo app); §13 item 12 revised 2026-11-23 (#2613); §12 item 8 added 2026-11-24 (#2657), and §6 rules 3 and 10 revised the same day (#2652); §6 rule 13 revised 2026-11-27 (*A message a command builds*, the owner's decision, #2657); §6 rule 12 and its row of §6.14 revised the same day (*A handler read at the event*, #2657); §4.4 revised the same day (*The claims of a call whose arguments are not apart*, #2657), and §3.4 the same day (*a walked body's own type variables*, #2657); §6 rule 3 and §11 items 3 and 10 revised the same day (#2657, closures and records read after a write); §6 rule 2 revised again the same day (#2657, functions held in a value); §11 item 11 added the same day (*A closure writes a field of a record it captured*, *The order of a callee's runs*, #2657); §6 rule 12, §8, §9 and §13 item 12 revised the same day (#2712: each latent gap code readers CR14 and CR15 found closed by its own rule); §7.1 added 2026-11-27 (#2549); §6 rule 8 revised 2026-12-06 (#2570), and §4.4 and §6 rule 8 again the same day (#2770); §4.1, §6 rule 8, §8 and §13 item 12 again the same day (#2771); §9 revised 2026-12-07 (#2773), and §6 rule 8, §8, §9 and §13 item 12 the same day (#2772, #2749); §13 item 5 again the same day (#2779); §5 and §6 rule 8 again the same day (#2570, #2550); §13 item 9 the same day (#2829), and again (#2831); §8 and §9 revised 2026-12-08 (#2832); §6 rule 2 revised the same day (#2501 item 1); §4.2, §6 rule 8 and §9 the same day (#2841); §6 rule 2 again the same day (#2837); §6 rule 13 again the same day (fact 4, a lambda's captures; a record's field slots of the message), and §4.1 the same day (#2839, a schema's record); §6 rules 2, 13 and 14 the same day (#2840: a function held in a value a callee answers; a message given up one location at a time; a decoding run of a schema value); §4.2 again 2026-12-10 (a `decoded` source of a supply decided at publication); §6 rule 13 and §7.1 the same day (#2863: fact 1 of a message a command builds needs a module that no module imports); §5.3 the same day (#2866, a return point is a time of its own); §6 rule 2 again 2026-12-11 (#2892, a fact of a function's answer applied by the cell); §7 the same day (#2920, a contract crosses a module whole); §3.4, §6 rules 2, 3 and 7 and §11 item 11 the same day (#2949, a write before the escape; #2948, a later read of a closure through its runs; Bike Wars: a callee's arms, a function handed whole at its instance, the answer of a closure run once); §3.4 again the same day (#2958, *The part asked*: a function that answers its argument as it is, read below its wide location); §6 rule 7 and §8 the same day (#2961, the cells of a callee's arms; #2962, a run keeps each name of a cell once); §8 and §13 item 5 revised 2026-12-12 (#2965: a run keeps few readings of a name, a join is walked once, the later reads of a write walk each value once; blind round GG: the closures of a value read are read at no depth bound); §5.3, §6 rule 12 and §6.14 the same day (#2975, code reader CR39: a memo node of `inline` and the slot of a branch `view`'s `let` are kept, and the lowering now says so); §13 item 12 again 2026-12-13 (#2976, a write between the store and the switch point; #2977, a write the callee parks after, and §7.1 with it: a contract's flags are 16 bits; #2989, the cell's own contents, written). §6 rule 13 and §11 item 6 the same day (#2985, code reader CR42: a send asks fact 2 of a message's record field slots). §6 rule 2 and §9 revised 2026-12-19 (#3030, #3031; #3035, a store between two of the holder's values; #3034, a use that no entry of the draft reads); §8 and §9 revised 2026-12-19 (#3036: a climb of the arms is a few steps; a join keeps the run of an arm that is a join of arms inside it; a join is walked once for the writes outside its arms); §8 and §9 revised 2026-12-20 (#3039: the meetings of an arm's run are counted; work past the budget is not done; a join may have several settled runs; a copy of a kept run is a moment of the count of bytes; the index of a write is made by placement, where a test first reads it, and counted; a large block of a walk is its own, and a safe build poisons it where it is let go); §8 and §9 revised again the same day (#3040: the tables of a run hold its places and count toward the bytes; a safe build gives a let-go block's pages back and closes them); §3.4 and §6 rule 2 revised again the same day (#3047, #3048: a function that comes back out of its holder; #3033, a function held below a capture flowed within its code's plays); §6 rule 2 and §9 revised 2026-12-21 (#3052, no function reaches a value unmet), and §8 the same day (#3054, the lost answer of a held function is walked once at a time); §8, §9 and §13 item 12 (e) revised 2026-12-22 (#3058, an old name that a covering name took the place of in the entry's own expansion); §0, §8 and §10 revised again the same day (the checker is beni's only ownership checker, the earlier v1 and v2 deleted; #2973; the costs from the ledger and research reports 166 and 171). §6 rule 13 and §7.1 revised 2026-12-23 (#2719: the checked core holds the checker's block of each module that the binary carries; the key's core term is over the implicit core modules); §4.3 and §6 rule 10 revised 2026-12-23 (#3100, a taken element holds what its list's element held); §6 rule 7 and §7.1 the same day (#3084, a callee's answers, and a `case` of the caller on the answer of a call applied by its arms); §7 and §12 item 5 the same day (#2569: core and the platforms are judged like the program once every build enforces, and a worded body is not trusted for a write); §6 rule 8 the same day (#2821, a write of what a function parameter answers asks the entries the write reaches). §7.1 and §13 item 12 the same day (#3108, a function a callee runs within the call and also keeps). §4.3 and §6 rule 10 revised 2026-12-24 (#3107, blind round LA: the obligation of a `taken` row's caller is checked). §7 revised 2026-12-24 (#3134: a worded body's write on its callers' ground is refused, built; #3135, what such a body answers, open). §6 rule 10 and §7 revised again the same day (#3135: a worded body that reaches JavaScript is checked against the part of its walk that is its own). §6 rule 10 and §7 amended 2026-12-24 (the owner's decision: the words of such a body are trusted; the comparisons are an aid). §6 rule 10 and §9 amended again the same day (#3161, #3160: every fact of a function parameter that a caller reads is compared with the walk of a body that reaches no JavaScript; a worded row whose own body reaches none hands nothing to unseen code). §6 rule 10 amended again 2026-12-25 (#3178: what a function that the body runs hands a callee that JavaScript can run past its words is the body's own escape). §6 rule 10 and §7 amended again 2026-12-25 (the owner's reserve rule, #3184: outside core, a worded body that reaches JavaScript is refused, `worded_body_calls_javascript`; the readings of a mixed body serve core only). §6 rules 10 and 13 amended again 2026-12-25 (#3190, #3189: at a call that the protocol does not judge, an `entry` row's record escapes). §4.4 and §6 rule 10 amended 2026-12-28 (#3286, #3287: the parts a location's cells come from; #3285, `List.map2` to `map5` take their elements). §8 revised 2026-12-28 (#3277: a later read leaves out the runs that are old for the write). §6 rules 12 and 13 and §7.1 amended 2026-12-28 (#3282: only a view with a handler read at the event is published; #3284: a tagger, a wrapper and another module's published message facts; #3283: what the runtime hands). §4.4 and §6 rule 13 amended again the same day (#3299: one constructor of a value at a time; #2987: a send gives a construction up one location at a time). §8.1 added 2026-12-29 (#3298: runs that share their history; specified, not built). §3.4 and §13 item 12 amended the same day (#3315: only the cells that a caller's type hides escape at a wide argument; #3316: the old cells of a `maybe` renewal that the code writes are new names). §6 rule 2 and §13 item 12 amended the same day (#3322: the record is no operand of a field called as a method whose function is beni code, a caller lets a receiver escape before its plays, and a version holds its root's functions). §6 rule 2 and §9 amended again the same day (#3327: a function held below a version is the root's, one handed on as a value meets its use as a held one, and a holder keeps it only by its own location; #3328: the check of a later read that left out the old runs builds no value at a cell's latest version). §3.4 and §8 amended the same day (#3293: a function's answer at a wide location of a callee that does not cast is read at the caller's part; a renewal that a holder the walk does not follow makes costs its width). §8 and §9 amended the same day (#3343: one pass removes the repeats of a run and finds the groups of its readings). §13 item 12 amended 2026-12-30 (#2834: a read of a thunk is a switch point). §8 amended 2026-12-31 (#3474: a run met again, and a run whose repeats were removed, is looked up; the argument atoms a call keeps for its result are emptied at the outermost call). §11 item 11 amended 2027-01-01 (#996: a hand-on to one holder that runs the function once keeps it `single`). §6 rule 13 amended 2027-01-01 (#3211, #870: a program record bound to a name that only the entry reads is the entry's record where it is made). §8 amended 2027-01-01 (#3209: a function's answer read at the caller's part keeps an entry above the part only where it is wide, and one below only where the caller's location is). §3.4 amended 2027-01-01 (#3547: at a holder's call, every part of a casting function's answer escapes where the caller hides a part). §6 rule 10 and §12 item 4 amended 2027-01-01 (#3085: a position that crosses a call). The owner
ordered it after research report 116: "Write the rules
and do a principled fix on the core. The core must have soundness." Report 110 §6 is the design this
kernel keeps; reports 111 to 115 are its history; report 117 measured this text's first implementation,
and §10 says where today's measurements are. The
section numbers here are referenced from the code (`kernel §N`): never renumber them (`CLAUDE.md` rule 2).*

*How to read a reference.* §6 is a list of rules and §11, §12 and §13 are lists of items, not
subsections. So **§6.14** means §6 rule 14, and **§11.2**, **§12.8** and **§13.12** mean item 2 of §11,
item 8 of §12 and item 12 of §13; the text also writes these as "§6 rule 14" and "§13 item 12". A real
subsection has a heading of its own (§3.4, §4.1, §5.3, §7.1). A name in italics after a reference, as in
§8, "A join is walked once", is the bold lead of a paragraph in that section.*

---

## 0. Scope

A beni `List` is a plain array. The checker accepts an in-place write only when no later read can observe
the old value. It judges lists and, since 2026-11-15, records (§11), since 2026-11-19 dictionaries (§12), and since 2026-11-20 a cell's contents (§13), with the loan rule for a cell that fibers share (§13 item
12), the later stage of the same rules that report 116 §5.4 names.

*Amended 2026-12-22, when the checker's branch merged (research reports 166 §2.9 and 171).* The checker is beni's
only ownership checker: the earlier checkers v1 and v2 are deleted, and its code is in `src/own/`, where v1's was. It enforces on a platform
chain that writes in place (`"lists": "in-place"`, `boundary.md` §5.2; `browser-inline` today): there
a write that it refuses is a compile error, and a record update that it accepts is written in place
(§11). A list, a dictionary and a cell's contents are still written by core's copying writers in every
build; only the oracle (`--lists-in-place`, `--sanitize-lists`) makes their accepted writes in place,
until #2569. On any other chain the checker does not run, except under `dump --stage=ownership`
(`Session.init`). Before this amendment this paragraph said that the checker ran only behind a hidden `--ownership=` flag and that
v1 was the production checker.

## 1. The principle

A write is safe when two things hold:

- **(a)** the writer may write: its target is `own`;
- **(b)** no other holder observes the old value: no other operand, no escape, no duplicate, no later read.

(a) is a fact about one reference, and the checker carried it as a permission from report 110 on. (b) is a universal
statement over every holder in the frame, and every hole of reports 111 to 115 was a state of the holder
model that meant "I do not know what this holds" and was read as "this holds nothing" (report 116 §2).

**The rule of this kernel: every fact that a verdict depends on negatively is derived from named, positive
facts, and a fact that no rule derives is the pessimistic one.** The negative facts of (b) are: no other
holder, no escape, no duplicate, no later read. The positive facts they are derived from are: the cells a
value holds (§3), the names of cells (§4), the reads, escapes and demands the walk records (§5).

The five forms report 116 §5.2 named are the five places where the old code had a state that meant
"unknown" and read as "empty". Each is closed by construction below:

| Form | Where | Section |
|---|---|---|
| a fresh cell has a name | `Contract.Src.fresh(k, escaped)`, `Frame.freshAtom`, `Frame.freshId`, `Check.siteId` | §4.2 |
| "no claim" and "no cell" are two values, the second with its reason | `Frame.Tag.outside` and `.unknown`; `Frame.giveUp` | §3 |
| a summary location is `twice` until shown otherwise; `linear` is derived | `Frame.partDup`, `Frame.deriveLinear`, `Frame.Linear` | §4.4 |
| one clock, the walk's | `Frame.timeOf` | §5.3 |
| no fact by a name | `Frame.methodCall`, `Frame.evidence`, `Frame.derivedEffect`, `Check.edgeEffect`, `Check.isSender`, `Check.wordedFn`, `Check.undescribed` | §6.10, §6.11 |

## 2. The facts and their kinds

The walk (`Frame.zig`) goes over one body in evaluation order and records these facts. Each kind has one
invariant, stated here and kept by every rule of §6.

| Fact | Kind | Invariant |
|---|---|---|
| a **value** | `Frame.Tag`: `none`, `outside`, `ref`, `built`, `join`, `closure`, `fnref`, `unknown`, `later` | its leaves (`leaves`, `allLeaves`) are every cell it can hold, as atoms (§3) |
| a **root** | `Frame.RootKind`: `outside`, `param`, `capture`, `local`, `answer`, `fresh` | every cell that enters a frame is an atom of some root; root 0 is the one root of every cell outside the frame |
| an **atom** `(root, path, entry)` | `Frame.Atom` | names the cells of one location of a root at or below a path; two atoms can be one cell only when they have one root, one entry and comparable paths (`overlap`) |
| an **entry** of a root the frame made | `Frame.REntry`: a run of atoms, `kind`, `twice` | the run is every cell of other roots the location can hold; `twice` is derived where the run is built (§4.4) |
| a **source** of a contract | `Contract.Src`: `outside`, `fresh(k, esc)`, `param`, `answer`, `twice` | each names cells; a location with no source holds none, as a fact of the body's walk (`Contract.zig` header) |
| a **use** of a function value | `Frame.Use`: `call`, `inner`, `top` | a known function leaves the known state only through `flow` (report 112 §2.6) |
| a **read**, an **escape**, a **demand** | `Frame.Read`, `.Escape`, `.Demand` | each carries the time of the walk's clock (§5.3); an escape owns a copy of its atoms (`esc_atoms`) |

## 3. Values: no state reads "unknown" as "empty"

### 3.1 `outside`: no cell of the frame, with its reason

`Tag.outside` (`v_outside`) is a value whose every cell is outside this frame. It is given only where a
positive fact says so, and the fact is the **position rule**: a top-level value is held by every reader of
the program and holds nothing that any frame made (`evalInner .top`); a function that captured nothing (a
named declaration, a constructor, a function in the default state) holds nothing of the frame
(`ctorValue`, `project .fnref`); a part of an outside value is outside (`project .outside`). Its one atom is
`outside_atom` (root 0), which refuses a write (§5, test 1) and overlaps nothing.

A top-level value is read through its contract (`evalInner .top`): it holds `outside` at each location
where an entry of its contract has a source, and nothing where none has, since a location with no source
holds none as a fact of the body's walk (`Dict.empty`'s values). A location that every entry of the
contract covers (`Loc.all`: a deep level that the contract reads through a type variable, §4.1) holds
`outside` where some entry has a source, and nothing where no entry has one (`topHolds`). *Research report
158: such a location held `outside` whatever the contract said, so `Dict.empty` read as `Dict Int R` had
`outside` at its deep level, and a write of a value taken out of it was refused.*

`Contract.Src.outside` is the same fact in a contract: a cell of a top-level value, a cell's contents, or
JavaScript's. What went into a cell or to JavaScript escaped in the frame that put it there (§5, test 3), so
such a cell holds nothing any frame may still write.

### 3.2 `unknown(V)`: no claim, and every cell of V

A value the walk cannot follow is `unknown` over the values it was made of (`unknownOf`): a part the place
graph does not name, a constructor with no row, a list literal whose place has no element step (§6.4),
the answer of unknown code, a `?` on a type that is not `Result` or `Maybe`, the value of markup (§6.12).
Its leaves are `outside_atom` and every leaf of V. It is `outside` only when each value of V holds no cell of the frame, which is then a fact of those values, not a
default. The answer of unknown code is `unknown` over its arguments and the callee (`call`, `methodCall`,
`type_dispatch`), after each of them escaped.

### 3.3 Giving up

Where the walk cannot say what a value is — a local read before its binding, code with no contract to read
in its rounds, a tag that is not an expression — it **gives up** (`giveUp`): the frame is `failed`, the walk
completes so that every line is made, every demand of the frame is refused (`finishDemands`), every line
the declaration's walk accepted is refused at the limit (`Check.gaveUp`: a send's, an entry's, a line of a
code whose own walk ended well, one judged before a later step passed the budget), and the
declaration **publishes no contract** (`Check.walkDecl` returns null, `Check.solveGroup` keeps null). A
caller reads a callee with no contract as unknown code. Safe builds assert that a declaration whose walk
gave up has no contract at `publish` (`Check.checkModule`).

The value of a local before its binding is `v_unbound`, which nothing reads: `evalInner .local` reads a
local only where its frame bound it, and safe builds assert it (`evalInner`, `capVal`).

Every `switch` over `Tag`, `RootKind`, `EKind`, `Src.Kind`, `Use.kind`, `Bir.Inst.Tag`, `Place.Kind`,
`Facts.Cause`, `Edges.Edge` and `Dispatch.Term` in `src/own/` has no `else`: a new kind compiles only once each reader
has a case. A tag that a reader takes the same way as others is listed with them under a comment that says why that
answer is right for it, and where it is not known to be right the answer is the pessimistic one (a refusal, `unknown`, a
given-up walk). A position that holds a closed set of tags, a pattern or a binding of a `let`, is classified once
(`Frame.patTag`, `Frame.letTag`), and a tag outside the set gives up the declaration. Where one or two tags are special
and every other goes to a reader that is exhaustive itself (`eval`: `let` and `case`, else `evalInner`; `call`: a
constructor or a top-level callee, else `eval`), the test is an `if`, not a `switch`. A predicate over the type store's shapes
(`fnType`, `isMarkup`, `isView`, `isSender`) answers no for any shape it does not name, which is the refusing side. (Research
report 148 noted ten
exceptions in `Frame.zig`; #2541 removed them.)

### 3.4 A value read at a type with more places than its own

A value has the layout of its own place, and it can be read at a place whose type has more locations: a
`Js.Value` that `Js.to` gives the type `List R` (`Js.to` is an identity, `apply`), a value of a type
variable read at `List (List b)`, a local that the type check generalised (`got = Js.to v`, `∀c. c`) read
at an instance of its type, a payload of a non-regular type, which the place graph folds onto a type
variable (`type T a = Leaf a | Wrap (T (List a))`). The value's own layout then has **one wide entry**
where the reading has a location and the locations below it. The wide entry names every cell at or below
its place, so it holds the cells of each of those locations, and **a reading of any of them reads all of
the wide entry**: it is the fallback that §4.1 names. The call map (`Loc.cover`) sends the wide entry to
the reading's entry at the same place, so a reading through the map alone found nothing below it, and a
location that can hold every cell of the value read as holding none.

`Loc.Table.holes(view, own)` names, for each location `j` of the reading, the wide entry of the value's
own layout strictly above it (`above`), and that entry again where the map puts it at another location
(`read`). Every reading of a value through a map reads `read[j]` with the entries the map gives:
`leavesSet` (the parts of a construction, the arms of a join, a frame's result in `finish`), `argEntries`
(what a call reads, writes, lets escape and answers of an argument, `argLeaves`, `pairedLeaves`) and the
flags of a call that `readBy` and `otherReaches` compare (`holeFlags`). Where a reading below a wide
entry passes a suffix (`argEntries`), a `var` or `opaque` entry above the part asked for is read too.
**A summary location below a wide entry is no single place** (`dup`, §4.4): the wide entry is one
location, and it cannot say that one cell is not at two of the summary's places (`Js.array [ x, x ]`
read as a list). Projections need no new rule: a step that a value's own layout does not have makes
`unknown` over the value (`project`). Worded rows read a parameter the same way (rule 10, `holdsAt`).

**Two locations below one wide entry are no two places of it.** A wide location holds one value, and the
locations of another reading below it can hold one cell at two of them (`Js.to (Js.from ( x, x ))` read
as a pair: both parts are `x`). Four facts that rest on "apart" are read so:

- **a callee's claim** (§4.4) is about its own locations. Where two locations of the caller's result
  are at one wide location of the callee's result, or at every one of them (`Loc.all`), the claim says
  nothing of them: they are tested by their atoms, as an answer's are, each pair that can hold one cell
  (`canShare`: two fields' slots, a slot and a list, cannot) (`apply`, `deriveLinearSplit`);
- **the apart-arguments rule** (§4.4): an argument read through a wide entry of its own that is above
  two locations of the parameter, or above a summary location, is not apart (`argsSplit`);
- **another location of the written operand** (§5, test 2): where the written location is below a wide
  entry of the operand's own layout, that entry is the written cells, and any other location of the
  signature below it, or at it, that the callee reads or answers reaches them, with no claim that the two
  are apart (`otherReaches`);
- **a part a result is read at** (`pairedLeaves`): where the part is no location of the argument's own
  layout and every entry is read, a summary location of the caller is no single place (`dup`).
  *Amended 2026-11-21 (#2594, #2580).* Where the callee is a cell's row (`Contract.cell_row`: `Ref`,
  `Deferred`, `Task`, whose JavaScript stores, answers and hands the value at a type variable as it
  is), its location is wide and the caller's is the location at that same place (no suffix below it),
  the part is the argument's cell at that place, and not every cell below it (`paired_exact`):
  `Ref.make [ [ 1 ] ]` holds the outer list at `r◆` and the inner one at `r◆[*]`, as the row's words
  say (§13 item 2), where before `r◆` held both, and a helper that writes `r◆` and `r◆[*]` was
  refused `disjoint` on one cell at its two operands. A parameter of a function that a cell's
  callback answers at the same place reads what the row hands there the same way (`Fn.once`,
  `answerSrcs`, `resolve_exact`), so the renewal `Ref.update r λv → List.push v [ 30 ]` publishes is
  `π1◆ := π1@1`, not `π1@1 π1@2`. Any other callee keeps the reading of every cell below: another
  row can build a new value at the variable of the argument's parts, which no word counts
  (`elementof a` answering `[ l[i][0], l[i][0] ]` read as a list of records, research report 156),
  and a walked body can answer such a row's answer; nor where a callee or a function handed to it
  casts. Where the argument has no entry at that place, every entry below the wide location is read,
  as before (`suffix_fallback`). A wide location of the caller's own reading still reads every cell
  below it.
  *Amended 2026-11-27 (#2657): a walked body's own type variables.* A walked body that does not
  cast makes no value of a type variable of its own: a value of type `b` in it is one it was handed
  (a parameter, a capture, the answer of a function it runs), a part of one, or the answer of a
  call. So where no call of the body can answer a new value of `b`, each value at a location of `b`
  is, at that place, the value one of its sources has there, as it is. A call can where its type,
  read in the body's variables, names `b` (`Frame.taintCall`): unknown code, markup, an entry's
  call, a decoding run, an identity that answers `unknown`, a row other than a cell's, and a walked
  callee one of whose sources at a location of its answer is not at the same place; and a value of
  no claim made of parts (`unknownOf`: a part the place graph does not name) can be at any location,
  so it takes the mark off every variable. So can a call
  that hands a function value to a callee whose supply at a location of a parameter of that function
  is not at the same place (that parameter's type there), or whose own answer is not (its answer's
  type), or that hands it where no contract follows it. A call of the frame's own function parameter
  or capture answers at the same place: the frame's caller reads that answer itself, through the
  function it handed. `finish` marks each `param` and `answer` source of a result location, and of a
  location of what the body hands a function parameter, **at the same place** (`Src.same_place`),
  where the location is a type variable's (`var`, the type there a variable of the store: the type of
  the body, or of the function parameter's pattern), no call of the frame named that variable, and the
  frame does not cast. A caller reads such a source as a cell's row's: a parameter's at the same place
  (`paired_exact`), what is handed there (`resolve_exact`), and the answer of a function that is
  handed there at and below the place asked, not every part of it (`SrcState.below`; a location the
  call map cannot place, `Loc.all`, is read as before). In the rounds of a recursive group the mark
  starts on (a draft with no source names no call) and a round can only take it away, so the rounds
  end at the greatest fixed point: a run that answers a rebuilt value runs a call that does, at some
  depth of the recursion. *Before, `List.foldr`, `Dict.foldl` and `Dict.foldr` into a dictionary of
  lists answered a dictionary whose storage, and the location of a function in a list, held every
  list of the accumulator, and a write of one was refused `disjoint` (`browser/inline/FoldRight`,
  `DictFoldLeft`, `DictFoldRight`).*

And a contract that holds one cell of its parameter at two places of its answer (`nonlinear`) answers no
value as it is: it is applied as a call, not as an identity (`isIdentity`).

**A construction read at a step its own place does not have.** The same holds of a value that is no
root: a construction read at another type of the same JavaScript shape (`backend.md` §4: a tuple, a
record of fields `a`, `b`, … and a constructor's value are one object of those properties), which a
platform function over `Js` can answer as it is. A construction names every part of its own place that
holds a cell, so a step its own place has and no part is at holds none (another constructor's argument,
a field whose value held no object); **a step its own place does not have is `unknown` over the
construction** (`project`, `builtAbsent`), as on a root.

**A record's slot that the value's own place has no slot for.** A record's object is a cell only where a
layout names its slots (§11.1). A tuple's or a constructor's object is no cell, since no write in place
reaches one; read as a record, its slots are a cell that no atom names, and every other holder of the
object reads it by parts that hold no location for it (a number, or nothing at all). So a reading of a
slot of the record at a value's root, where the value's own place is no record that names the field and
no wide place, holds `outside` as well as what the map gives (`rootSlotLost`): a write of it has no claim.
It is applied at each reading of a value through a map — `leavesSet` (each part of a construction and
each arm of a join is read at its own place, so the slots below a value's root are asked of the part
that holds them) and `argEntries` (a callee's slot of its parameter's root) — at the update of a value
whose type does not name the slot (`slotAtoms`), and at a write of a slot that holds no cell: a record
always holds its object (§11.2), so a slot write whose atoms are none (a tuple of numbers read as a
record, which is no cell at all) writes an object no cell names (`recordUpdate`, `applyAt`).

**A cast.** Two places of one call can be two types of one object where a callee answers a value of
another type than the one it was handed (`Js.to (Js.from x)`):
- an identity whose answer is read at another type of parts than its argument's own, both concrete, with
  a field slot or a constructor's argument that no location of the argument's own layout covers (the
  call map, `cover`), answers `unknown` over the argument (`punned`; any location of any kind since research
  report 148, below). The constructor's argument is the
  other half of rule 5's "another constructor's argument holds none": a step names a constructor by its
  position, so `V`'s argument and `X`'s are one step, and a value built as `Y xs` of
  `type W = X (List Int) | Y (List Int)`, read as `type V = V (List Int)`, has that step in its own place
  and no part there, though `V u` reads `.a` with no test. An array read as another type of array (`List
  a` as `Builder a`) has every location covered, and is no cast here;
- a contract that pairs a wide location of a parameter with a wide location of its answer, below which
  the caller reads a slot (`argEntries`, from `pairedLeaves`), or a wide location with a concrete one
  (`toR : a → R`, `toR x = Pun.conv x`: the answer's slot `.a=` holds the parameter's one location;
  `castSlotLost`), can be a cast, and is read as one: the slot's
  record is the argument's part at the parameter's location, and the slot below it is the label path the
  caller asks there. It is held only where the argument's own layout has a slot at that path, or a wide
  entry at or above it (`slotHeld`); else it holds `outside`. A label path is a test here only outside a
  cycle: the call map pairs a cycle's deep level with its entry level, which name one place by two paths,
  so in a deep level a slot of the same field holds it.

*Research report 147: a tuple read as a record through `Js.to` (`run/RecordPunTuple`) projected `.a` on
the tuple's construction to `none`, so a push of `p.a` wrote no cell the checker knew of; and a function that
updated a tuple of numbers or a constructor read as a record (`run/RecordPunHelper`,
`run/RecordPunConstructor`, `run/RecordPunAnswer`, `run/RecordPunDeep`, `run/RecordPunBeside`) wrote an
object no atom named, so the caller's demand was of nothing, or of the lists beside it, and was
accepted. Its review found the two casts: a constructor read as another type's (`run/RecordPunOrdinal`),
and a function of a type variable that answers its parameter as a record (`run/RecordPunGenericCast`).*
What stays open: a cast of a value whose type has a cycle, read at a type whose slot of a field is in
the deep level where the value's own record of that field is another object (#2540).

**Every location a cast's reading has that the value's own place does not.** The cast above is not
only of slots and constructors' arguments: an `Int` read as a list, a list of numbers read as a list of
lists, a tuple of numbers read as a tuple of lists each read a location — an array — that no location of
the value's own layout covers. The map answers `none` for it where the value's own layout is empty and
`Loc.all` where it is not, and the readers of the answer go through the map the other way (`argEntries`,
`leavesSet`), where no entry of the value's own layout is at it: they found nothing. So an identity whose
reading has **any** location that the map leaves uncovered (`none` or `Loc.all`), of any kind, answers
`unknown` over its argument (`punned`); so does an identity of a value of no cell (`v_none`: a number)
read at a type with a location, whatever the argument's type was (`fromInt n = Js.to (Js.from n)` reads
`n` through `Js.Value`), and at a type variable too (`unhide : Int → b`, read by its caller as a list).
Otherwise a type variable or an opaque type of the reading is no pun: it is a wide entry, which §3.4's
first half reads.

**A value read at a type with fewer places than its own.** The converse holds too: `hide : List Int →
Int`, `hide l = Js.to (Js.from l)` answers the list as a number, and a later cast reads it as a list
again. The reading has no location for the list's array, so no reader of the answer can name it, and
nothing then says who holds it. Each location of the value's own layout that no location of the reading
covers (`cover(view, own)` is `none` where the reading's layout is empty, and `Loc.all` where it has
locations elsewhere) holds cells that **escape at the identity** (`narrowed`): a holder no rule follows.
So does each **wide** location of the value's own layout (a `Js.Value`, a type variable), whose cells can
be at any place below it, where the reading at its place is not wide and has a part of no location below
it (`Loc.holeAt`: `List Int`'s elements, a record's `Int` field, `Maybe Int`'s argument). *Until research
report 150 the text said that a location at `Loc.all` is held by every entry of the reading, "and nothing
is lost"; but a part of the reading at a type of no location is `outside` (below), so `( _, h ) = Js.to
(Js.from ( x, x ))` read as `List Int × Int` gave `h` nobody's cells (`run/CastPairNoLocation`).* So **a
value whose type has no location holds `outside`**, as a fact: whatever a cast
put in it escaped there. A parameter, a capture, a part of a root, a construction of parts that hold
anything and the answer of a call, each of a type of no location, is `v_outside`, never `v_none`
(`rootVal`, `capture`, `project`, `built`, `unknownOf`, `applyAt`): such a value is read nowhere but
where a cast reads it at a type with a location, and there it has no claim (a cast handed to `Maybe.map`
as a function value reads the `Int` in a parameter's `Maybe` as a list). A literal is `v_none`: it holds
no cell at all. And where a callee answers what it was handed at a location the caller reads as a list,
the argument gives no cell there (none, or only a record's slots), and the argument's type holds no cell
at that path (`Int` at the callee's `a`, read as a list at its `b`: `un : W a → W b` cast what it was
handed), the caller's list holds `outside` (`pairedLeaves`, `Loc.emptyAlongLabels`). A reader of a value
of an empty layout then reads nothing (`Frame.checkPlaced`, §9).

**A contract's location that the caller's reading does not have.** The same holds where no cast is
written at the call: a contract is written for the callee's own type, and a caller reads the answer at an
instance of it, which can have fewer locations (a type variable filled in with `Int`, `Maybe b` read as
`Maybe Int`, a pair whose second part is a variable read as `List Int × Int`). The answer is the same
JavaScript value whatever type the caller reads it at, so what the callee put at such a location is there,
and a cast reads it back. The call map pairs each location of the reading with one of the contract's
result (`Loc.cover`); a location of the contract's result that no location of the reading is paired with,
where none is paired with `Loc.all`, holds cells that no reader of the answer can name, so **its sources
escape at the call** (`Frame.escapeUnplaced`), each as the call reads it: a parameter's cells, the answer
of a function parameter, a cell the callee made. That another location of the answer holds the same cells
is not enough: a part of the answer at a type of no location is `v_outside` (above), so `( _, h ) = g x`
reads `h` as holding nothing of `x`. The same holds where a function value meets the holder it is handed
to: its contract is written for its own type, the holder reads its answer at the holder's type, and a
result location of the function that no location of the holder's answer holds (which `answerOfCode`
skips: the function's type is wider there) lets what it holds escape where the function meets the holder
(`Frame.escapeUnplacedAnswer`; `apply : (a → Int), a → Int` handed `cast : a → b`). A location whose every source names no cell a reader
could miss is skipped (`holderGivesNone`): a parameter location at whose place the holder's parameter
type has no location (`List a → List a` held as `List Int → List Int`), a capture of no cell, a cell
the function made that no other location of its result holds, that it did not let escape, that it
left in no cell (a renewal) and handed no function (*amended 2026-11-22*, #2598: before, only the other
locations of the result were read, and a cell the function also stored or let go was skipped). **A location placed
nowhere never holds nothing.**

**A cast hidden behind a type variable.** A location of the contract's result that the reading does
have can still hide cells: where it is wide (a type variable) and the body put there a value of another
type, the caller fills the variable in, and a part of no location below it (`b` read as `List Int ×
Int`) holds cells of the value that no reader finds (`g x = Js.to (Js.from ( x, x ))`). A body that reads
a value at a type variable that is not the value's own type (`narrowed` with a reading of a type
variable), that calls a callee whose contract says so, or whose worded row puts a wide location at
another type's place (`returned a → b`, `Check.castsAt`), **casts** (`Contract.casts`). At a call of a
callee that casts, or that is handed a function value whose code casts (`argsCast`), each wide location
of the result that the caller reads with a part of no location below it lets what it holds escape
(`Frame.escapeHidden`); where a function that casts meets a holder that reads its wide answer location
at a location that is not wide, what that location holds escapes there (`escapeUnplacedAnswer`). A
callee that does not cast answers at a type variable only values of that variable, whose cells each
reading names where the argument's own type does: `Maybe.withDefault m []` read as `List Int` is no
cast. The flag is the pessimistic side: it is set for the whole contract, and a caller of a function
that casts casts too. A `Js.Value` read at a type variable does not set it: `core/` keeps values in
JavaScript arrays and objects and reads them back so, and the flag made every list function cast. What
the `Js.Value` was made from decides instead (*What a value was made from*, below).

**A value of no location in a typed answer** (research report 158). An argument of a type of no location
holds `outside` (above), and a call reads a parameter source of the callee's result as the argument's
leaves (`expandSrcs`), so a callee whose places put the parameter at a location of the result put
`outside` there: `Dict.insert`'s walk reads the key and the value of a tree at one place (`k` and `v` are
one place, and a deep level read through a type variable is `Loc.all`, §4.1), and every value of a
dictionary built by `insert` with an `Int` key held `outside`, which refuses its write. A callee that does
not cast, handed no function value whose code casts (`Contract.casts`, `argsCast`), answers a value only at
a location of the value's own type (*What a value was made from*, below); the reading has a location at
the entry, and the argument's type has none, so the two are two types and the argument is not there. So
at such a call **a parameter source whose argument is of a type of no location gives nothing at an entry
of the reading** (`SrcState.typed`). A call of a callee that casts reads it as before: the cast can put the
argument anywhere, and whatever a cast put in the `Int` escaped where it was cast.

**A cast function in a holder** (research report 158). A function value that casts (`Contract.casts`) answers
what it was handed at a depth no type names, and a holder hands it values through the holder's own layout
of the function's type, which can have no location for them: an `Int` that a cast made of a list, handed by
`λy → k y` to a captured `k = Pun.conv` (a supply at a location of no location is no source). Read at the
holder's answer, the function's sources then named nothing, and the answer was a list nobody held: the lambda's
caller wrote it in place while the list it was cast from was read after. So where the code of a function in
a holder casts and the holder reads its answer at a location that is not wide, the answer is lost
(`answerOfCode`, `lostAnswer`: `outside` and every argument in sight). A holder that reads the answer at a
wide location keeps it whole there, and `escapeUnplacedAnswer` applies as before. *The second review of
research report 158 found it on the base: `run/CastCapturedLambda`, a lambda and `Maybe.map`.* Where the
caller of such a holder reads the holder's wide answer location at a type with a part of no location, the
escape at the call (`escapeHidden`) covers every part of that function's answer held there, not the part the
holder's entry names (`SrcState.whole`, as `allSrcs` covers every cell of a parameter at its entry): the
function casts, so a cell its answer holds below that entry can be at the hidden part. So do the answers of
every function argument and every held function where the callee itself casts. The answer of a function
argument that does not cast, beside one that does, is read as the call reads it: it answers at its types
(*amended 2027-01-01*, #3547: `apply Pun.storedL x0`, with `storedL : stored a → List b` and JavaScript `(a)
=> [[a]]`, read as `List (List Int)`, holds `x0` at an `Int` element; the holder's answer holds the
function's answer at its root, and the escape read only the root, the fresh list, so the push of `x0` was
accepted while the list cast back from the `Int` was read after: `run/CastStoredHolder`; its safe twin, a
cast row beside a row that does not cast, whose answer holds the list at a location the caller has,
`run/CastStoredHolderTwin`).

**A wide parameter answered at a wide result location** is the argument, or its part there, as it is,
read at the caller's type (`Frame.escapeWide`): where both are roots, as an identity's (`narrowed`);
elsewhere (`Maybe a → b`, `List Js.Value → b`, `{ r | v : a } → b`), where the argument's own type at
the parameter's place (`Loc.placeAt`) hides a cell from the caller's type at the result's place (`hides`:
`narrowed`'s test of types alone), the cells of the argument at each location of its own layout that the caller's type hides escape (`hiddenLeaves`: a location no location of the reading covers, or a wide one of which the reading has a part of no location below), and no other, where neither the callee nor a function handed to it casts and every location the reading does not cover is wide; otherwise every cell of the argument there escapes, for only a cast reads a value at a type that is no instance of its own, and its cells are then at other locations than the contract names (`asList [ xs ]` answers `xs` at the element of a `List (List Int)`) (*amended 2026-12-29*, #3315: before, every cell of the argument there escaped, so `{ x = 9, trail = [] }`, a local the check generalises to `{ trail : List a, x : number }`, pushed onto a `List Ball` let the ball escape, and a later write of it in place was refused; the caller names the other cells through the call map, as it does where nothing is hidden: `run/FreshGeneralisedPushed`, its live twin `run/FreshGeneralisedPushedLive`); where the caller reads it
at a type variable of its own, a value of another type than the variable (not a `Js.Value`) makes the
caller cast, so its own caller reads it (`λ⊤ → fm (Just ( x, x ))` with `fm : Maybe a → b`). A function value of that
shape that meets a holder which reads its wide answer location at a location that is not wide lets what
it holds escape, unless the holder's parameter and answer are one layout and the two locations one place (`List.reverse` held as `List Int → List Int`)
(`escapeUnplacedAnswer`), or, for a function handed whole as a call's argument, its own type at that call
(the instance the call site gives it) reads the parameter's place and the answer's as places of which
neither hides a cell from the other (`hides`, both ways, as `escapeWide` reads a call;
`instanceReadsSame`) (*amended 2026-12-11*): the holder hands values of that parameter type and reads
the answer at that answer type, so the argument as it is names its cells at the type it is read at.
*Before, `List.filterMap [ redShot, greenShot ] identity` let every cell of the shots escape (the
holder's `a → Maybe b` is two layouts, though its instance is `Maybe Explosion → Maybe Explosion`),
and Bike Wars' `update` wrote no explosion in place (`run/IdentityHandedAtInstance` and its live twin,
a function that answers its argument as it is at another type).* At a call of a callee that casts, the escape of a
wide location covers every cell of a parameter at its entry (`allSrcs`), not the part a reading would
take: where the body cast, the part is not where the types say. *What this did not cover* (research report 150 §11): a
path that no place step names (a deep level of a cycle, a row, the inside of a `Dict`), an argument of
the caller's own type variable or a function value, and a `Js.Value` inside a container cast at a type
variable in a frame whose own result is that variable (`λ⊤ → fromMaybeV (Just v)`). Research report 151
covers them by the three facts below: every cast of one type variable to another is seen where it is
written, so a callee that does not cast answers at its type variable only values of that variable, and
the paths that `escapeWide` skips hide nothing a type can; a `Js.Value` at the parameter's location is
read as what it was made from.

**The part asked** (*added 2026-12-11, #2958*; `Frame.answerSrcs`' `as_is`, `partAsked`). A known function
whose result location answers its own wide parameter location at the same location, as it is
(`Src.same_place`, a walked body's own type variable), in code that does not cast (`Contract.casts`),
and whose instance at the call reads that place of the parameter and of the answer as one type
(`instanceReadsSame`, above), is, to its holder, the function `λy → y` at that instance: each part of
its answer is the part of what the holder hands it at the same place. So where the holder's caller
asks a part of the answer below the wide location (a record's slot below `Maybe E`'s argument, read at
`List.filterMap`'s `Maybe b`), the answer there is what the holder hands at the same labels below the
parameter (the labels from the result location down to the holder's answer entry asked, then the
caller's suffix), read as any part of an argument is read (`argLeaves`, with §3.4's wide readings of
the argument's own layout), and not every cell below the wide location. A question of every part
(`whole` with no `below`) names no part and is read as before; so is a holder's entry that is not on
the path asked. *The argument:* `λy → y` at `T → T` is a walked body whose answer holds, at each
location of `T`, the parameter at that location, and its contract says so location by location; a
function of a type variable that answers its parameter as it is, with no call that can make a new
value of the variable and no cast, answers the same JavaScript value, which the instance reads at the
same type. *Before, the answer of `identity` read at `Maybe E`'s record read both slots of the record
at each slot, so a record at the slots of two fields was one cell at two places of a summary location:
`List.append (List.filterMap [ made ] identity) es` held each element `twice`, and Bike Wars' `stepGame`
answered its `explosions[*]` as `twice`, which refused `update`'s write at the entry
(`run/IdentityPartAsked`; its live twin `run/IdentityPartAskedLive` puts one record at two places of
the list, and stays refused).*

**What a value was made from** (research report 151). Where a value's cells sit is a fact of the walk,
not of the types alone, and three facts say it; where one does not hold, the frame casts, or the cells
escape:

- **A type variable is a type, not a place.** The place graph has one place for every type variable:
  `a` and `b` are one place, and so are `List a` and `List b`. Two places that are one are one type only
  where their types are one: one variable of the store, or one structure whose parts are one type each
  (`Mod.sameType`; the type at a location is read through elements, a tuple's parts and a record's
  fields and a constructor's argument written as a type parameter, `Mod.typeAt`, `typeAtPath`,
  `ctorArgType`, and any other step is another type, the pessimistic side). So a
  row whose word puts a wide location at a place of another type casts by its types (`returned a → b`,
  `stored a → List b`, `aliased a → b`: `Check.castsAt`, `aliasedCasts`; rule 10), at every instance:
  before, the places said "one type", the row had no mark, and a caller that filled both variables
  with `List Int` read it as an identity, though its JavaScript `(a) => [a]` puts the argument at an
  `Int` element (`run/CastRowSameLayout`, `CastRowSameRecord`, `CastRowAliased`). And a value read
  through an identity at the place it has, where that place has a type variable (`Js.to (Js.from v)`
  with `v : a` read at `b`; `fm : Maybe a → b`), casts unless the walk knows the value is of the
  reading's type (`Frame.varAtVar`): a part of a parameter, a capture or a root the frame made, by the
  type of the root (a parameter's pattern, a capture's local, the instruction that made it) and the
  steps of its path; a tuple or a record built of values of the types of its parts; a join of such
  arms; or a value of the expression's type, since a value has the type of its expression unless an
  identity read it at another type, and each identity is judged so where it is (`valIs`, the argument
  instruction's type). Before, `own == place` read as one type, and a callee that cast `a` to `b` did
  not cast (`run/CastVarDeepLevel`, `CastVarFunctionValue`). A type variable inside the reading (`List
  b`, `b × Int`) is filled in by a caller as one at its root is: a location of the value's own layout
  at or below it that is not a type variable at its place casts (`narrowed`).
- **An identity is what the build writes, not what the words say.** `returned a → Js.Value` is as true
  of `(a) => [a]` as of `(a) => a`. A call answers its argument as it is (`Frame.identityCall`; the
  argument read at the reading's type, `narrowed`) where its contract is an identity's and does not
  cast, and at an answer of a function type only by the fact below (*amended 2026-12-20, #3047*: a
  source there names what the function captured, not the function; §6 rule 2, *A function that comes
  back out of its holder*); where the walked body answers its one parameter itself, whole, through identities only, whatever
  type it read it at (`Contract.exact`: `conv v = Js.to (Js.from v)` at `a → b`; a call of it is the
  argument read at the caller's type, a function value of it keeps the cast mark, since its holder reads
  its answer at the holder's types); or where the build writes the call as its argument: `Js.from` and `Js.to` of the core package,
  which the backend compiles to nothing (`Mod.emitsArgument`, keyed as `js/JsIntrinsic.zig` keys them:
  the core package, the module `Js`, the declaration's name; a module of another package of that name
  is an ordinary module). That is a fact of the code the build writes, and the one place the kernel
  reads a declaration by its name (rule 11). A row that casts is a call: its answer is read where
  `escapeHidden` and `escapeUnplacedAnswer` read a cast's (`run/CastRowMapped`, `CastRowGeneric`). A
  callee that casts can also hand a cast value on, to a function parameter (`feed x g = g (Js.to
  (Js.from x))`, whose argument the caller's function reads at its own type and casts back), or answer
  the answer of a function parameter below its answer (`ans g = Js.to (Js.from (g ⊤))`), where
  `escapeHidden` reads the answer only as the caller's reading names it. So at a call of a walked callee
  that casts, each cell that the contract hands a function parameter escapes (its supply: an argument's
  cells, and every cell another function argument's answer can hold), and so does every cell of a
  function argument's answer that the contract answers (`escapeHandedOff`, `escapeAnswer`; research
  report 151's review). A row says it in its words, which say what is a cast, so its call needs no
  more: a cast placement of a function parameter's
  answer (`once returned (⊤ → a) → b`) makes that answer escape (`Fn.ans_escapes`), and a supply of a
  type variable's or a `Js.Value`'s location at a function parameter location of another type (`feed :
  borrowed a, once returned (b → c) → c`) makes the location escape. The type at a constructor's
  argument is read where the type's declaration writes it as one of the type's parameters
  (`Mod.ctorArgType`: `Just a` of `Maybe a`); any other argument is no type the test names.
- **A `Js.Value` is what it was made from.** A value read through an identity is the value it was:
  `Js.from x` is `x`, and `Just (Js.from ( x, x ))`, of type `Maybe Js.Value`, has the pair as its part,
  which a reader of the part reads (`Frame.partAt`, step by step from the place of each part reached;
  `escapeWide` reads it at the caller's type, `run/JsValueMaybeInThunk`). A `Js.Value` the caller
  handed (a parameter, a capture, a part of one) is the caller's: the caller reads it as it made it,
  where it reads the answer. A `Js.Value` the frame made of parts — the root of a call that put cells
  in it (`Js.array [ Js.from x ]`, `Js.object`, a function that answers one), a construction, an
  `unknown` — holds them below its place, at a depth no type names (`madeOfParts`): read at a type
  variable, or at a type with a type variable at or below the place of the `Js.Value`, each cell it
  holds escapes there (`readAtVar`, `narrowed`; `run/JsArrayAtVar`, `JsObjectAtVar`,
  `JsArrayAtListVar`). Where no step names the part (a cycle's deep level, the inside of a `Dict`), an
  argument the caller made of parts lets its cells at the parameter's location escape where the
  reading has a type variable or a part of no location there (`escapeWide`). The answer of unknown
  code (`Js.get`, `Js.call`, `Js.at`) escaped already, so `core/` loses nothing: every demand of the
  2 796 ownership roots has the verdict it had (research report 151 §7).

*Research report 150: a worded row whose result had no location dropped the parameter it put there
(`run/WordedReturnedNoLocation`, and `stored`, `elementof`, `taken`, `copyof` and a function parameter's
answer, rule 10); a call whose instance has fewer locations than the contract dropped them the same way
(`run/WordedMaybeInstance`, `run/GenericAnswerAtInt`, `run/GenericAnswerInPair`, `run/MapAnswerAtInt`),
and so did a function that met its holder (`run/FunctionAnswerAtInt`). The cost: where the argument's own
layout is one wide entry (a `Js.Value`, a folded payload), the source at such a location is all of it, and
it all escapes (research report 150 names the fixtures this refuses).*

*Research report 148: an audit of every place in `src/own/` where a missing fact can become an empty
answer, for the mistake of reports 146 and 147. A helper that cast a list to an `Int` let its contract say
that it keeps nothing (`run/HostValueNarrowInt`); an `Int` read back as a list was a list nobody held, in a
body (`run/HostValueWidenInt`) or in a platform function of `Int → List Int` (`run/HostValueFromInt`); a list
of lists read as a list of numbers and back lost its inner arrays (`run/HostValueNarrowList`). Its review
found a value of no cell read back through a type variable: answered as it is (`run/HostValueVarAnswer`),
in a constructor (`run/HostValueVarCtor`), in a record (`run/HostValueVarRecord`), and by a cast handed to
`Maybe.map` (`run/HostValueVarMap`). A first fix that refused every list write of no cell refused
`bench/corpus`'s `FormValidation.andMap`, whose `++` writes `Invalid`'s list of a `Valid` construction: a
write of no cell is a dead constructor's argument there, so the rule went.*

So the cells of a converted value are where the value is: a cell the host made is `outside` already
(the answer of unknown code, §3.2), and a cell of the frame that went through `Js` and came back is
still that cell, at every location the type gives it. *Research report 146: `Queue.takeAll` and
`Queue.takeN` make their answer with `Js.to` from a `Js.Value`, and their contracts said that the
elements hold nothing; an element was then a cell nobody else held, and `{ v | x = 99 }` of a record
taken back out of the queue was accepted while the program read the record. `Schema.describe`'s
definitions, the elements of `Schema`'s engine lists (`fieldList`, `variantList`, `ctorList`) and the
input of an issue (`Json`, `Schema`) were the same; and so were writes below the folded payloads of
the corpus's polymorphic recursion, which the checker accepted though their fixtures say each is a list another
holder reads (`run/SanitiserFoldedType`, `run/SanitiserFamilyRead`, `ownership/OneListTwoLevels`). The
review of the report found the four facts above: a platform function that answers `( x, x )` at a type
variable had a contract of one location, and a caller that read the answer as a pair wrote one part in
place and read the other (`run/HostValueSplit`).*

*Amended 2026-12-29 (#3293): **a function's answer at a wide location is read at the caller's part.**
Where a callee that does not cast answers or renews, at a wide location of its own, what a function it
is handed answers, the caller's location below it reads the entries of that answer at its own part
(the labels below the callee's location), not every entry the cover finds: a callee that cannot take a
value at a type variable apart leaves each part of the answer at its place. §8, *A renewal that a
holder the walk does not follow makes costs its width*, has the rule and its cost.*

## 4. Names

### 4.1 Locations

A location names the cells of a value by its type: a path of labels through the place graph, with one
location for the entry level of a type cycle and one for its deep level (`Loc.zig`, report 111 §2.1). The
call map (`Loc.cover`) maps a caller's locations to a callee's; a location it cannot map is covered by
every signature entry (`Loc.all`), the pessimistic side. So a reader that narrows a question to the part
at one label path keeps each location at `Loc.all`, whatever its path: the answer of a function at a
part of the holder's answer (`answerOfCode`, `answerOwn`, the frame's own function's, `DraftSink`) and
an argument's part (`argEntries`). *Amended 2026-12-06 (#2771): those readers kept only the entry at the
part's own path where the function's layout had one, and the entries at `Loc.all` (a deep level of a
cycle the signature reads through a type variable) were not read.*

**Two layouts' locations are compared only through the call map** (`Frame.locsMeet`, `anyMeets`). Two
layouts are two readings of one type position, and one can be wider than the other: a type variable
where the other has `List Int`, or a row `{ r | n : Int }` where the other names `items`. The row's
location is no prefix of the field's, so a label path says nothing about whether two locations share a
cell. The map, read in both directions, does: where it maps an entry to an entry of the other layout that
is no narrower, that entry holds every cell of it, and since the entries of one layout name apart
positions, the answer decides whether the two meet. Where neither direction decides, the two meet. Label
paths are compared only inside one layout, or to narrow a wide entry to a part that the type names at
exactly that path, with all of the entry as the fallback.

The map itself pairs a location of a deep level by its label path only where the signature reads that
cycle's region with no type variable and no row (`Loc.cycleWider`). Then the region's type is concrete,
the caller's type there is the same type, and each deep location names the same cells in both. Where the
signature has a variable or a row there, a type argument can name the container again (`Tree2 T`, where
`T` holds a `List (Tree2 T)`), at that variable or in a cycle nested below it, and one deep location of the
caller can hold cells that the signature names at several entries; a location can stand for several
places, so no sample path decides it. Every match the map can take inside that deep level — the location
itself, a wide entry above it, or a row that holds its field — then answers `Loc.all`.

**A reading with the signature's own layout** (research report 158). The danger above is a caller whose
layout splits what a wide entry of the signature names: its places name the container again below the
variable. A reading whose layout is the signature's own, one layout of one place (`cover(sig, of)` with
`sig == of`), has no such split, so each of its locations is the signature's location of the same label
path, a deep level's included (`Loc.cover`): a recursive call at the type the function declares, or a
helper of the same module over the same type (`balance` called by `insertHelp`). This holds only where the
type is regular: a non-regular type's family has one place for all of its instantiations, whose payload
names cells at every depth (`ownership-v2.md` §2.1, *A family*), so `T (List a)` and `T a` are one place of
two shapes. So the place must have no family below it (`Loc.familyBelow`: no `var` place other than the
one place of every type variable, `plain_var`, and none with a step, which a family's payload and a knot
of a type with no name are). *Before, the recursive call of a generic tree's insert was `Loc.all` at its
deep level: each deep location of the answer held every source of the result, keys and values, both
levels, and the answer was `twice` there.*

*Research report 124 F1: the entry compared a
model location with a contract's location by label prefix, so a function over `{ r | n : Int }` held
nothing of the model; report 167 found the same in the composition of answers and of supplies
(`answersAt`, `slotsOf`, and the label tests `Loc.noObject` and `Loc.belowWide`, now deleted) and in a
constructor's row (`ctorValue`); its review found the call map pairing two deep levels of different
cycles (`Loc.cover`).*

**A location of a part that the whole's layout does not name.** A projection maps each location of a
part to one of the whole's (`Loc.Proj.up`, and a path's `to_root`); in a folded type (polymorphic
recursion, §3.4) a location of the part can have none. It can hold any cell of the root, so a reader of
it reads every entry of the root (`leavesOwnWalk`), a test of it reaches (`refReaches`), the index of a
construction's parts reads that part for every entry (`builtIndex`), and an `elementof` row with such a
location is the pessimistic row (`Check.wordedContract`). *Research report 148: these read nothing; in
the corpus's polymorphic recursion a function that pushed an element of its parameter's folded payload
then had a contract that wrote nothing of its parameter (`PolyRecBranch.ww`).*

**A part of a root reads the entries below it** (`Frame.rootReach`, `runsReach`, `entriesBelow`). An
entry's run is every cell of other roots that its location can hold (§2), and a part names exactly the
locations its path maps to (`to_root`). So a read of a part of a root the frame made tests the runs of
those entries and no other: a read of one part of a pair is no read of the other, whatever made the root
(a construction, a call's answer, a cell's contents). A part with a location the root's layout does not
name reads every entry, as above. *#2583: a call's answer read whole at each of its parts, so
`case sel p of ( a, b ) → … List.push a 8 … b` was refused; `run/CallAnswerPartsApart` and its live
twin.*

**A schema's record** (*added 2026-12-08, #2839*). A `schema` declaration's `Type` and `Encoded` are
types with no annotation in the source: the checker expands each from the declaring module's resolved
plan, the endpoint written as a term (`Types.planEndpoint`). A type of the store (the type of a
parameter, a local, the model) has that expansion, a record with its fields and so its slots (§11
item 1). A type a declaration writes (a constructor's argument, an alias's body) is read from the
declaration's terms (`own/Applied.zig`, the place graph's `applied`), and there an endpoint was a `var` place, one wide
entry (§3.4). So one type had two layouts by where it was read: in `type Msg = Loaded (Result E (List
Todo.Type))` the rows were one wide entry, `#Loaded.0#Ok.0[*]`, where the model's `todos : List
Todo.Type` had `.todos[*].done=`, `.id=`, `.title=`. `update` answered the wide entry at the list and
at each slot, which reads as one cell at four places, and rule 13 kept the message from being
`update`'s own. **The place of a record endpoint is read from the same plan term the checker
expands** (`schemaRoot`, `ofSchema`, `ofPlanTerm`, read as `close` reads the store's record), so a
type has one layout wherever it is written: a schema's record under a constructor, in a list, a
`Maybe`, a `Result`, a tuple, a record or a `Dict`'s values has the slots the model's has. The place
is the type's, as every other place is, and claims nothing the type does not say. Three endpoints
stay `var` places, the pessimistic side, in both readings: a tagged schema's (a nominal type whose
constructors no term of the plan describes, as the store has it), one met again while it is being
read (a record schema that names itself, which the type check refuses today as a recursive alias:
the guard keeps the read finite), and one whose module has no plan. The deleted v2 read every endpoint as a
`var` place still (its input had no graph). *`browser/inline/CommandSchemaRecords`, refused before
at its push onto the model's list, and its live twin `CommandSchemaRecordsLive`, one record at two
places of the message's list.*

### 4.2 A fresh cell has a name

A cell a body makes is `Src.fresh(k, escaped)` in its contract: `k` is its **allocation site**, `escaped`
says the body let it escape. Two sources with one `k` may be one cell. In the caller, the sources `fresh(k)`
of one callee read at one holder are **one root** of kind `fresh` (`freshAtom`, keyed by the holder's
`Use.key`, the contract and `k`), so a cell at two result entries overlaps with itself, a cell handed to a
function parameter and answered is the cell in the result, and a cell the callee let escape is noted as
escaped at the call. A known function's cell that it hands a function it captured is read at the inner
use of that function, and is keyed by the known function's own use, as its answer's cells are
(`resolve`, `answerSrcs`). *Research report 165: it was keyed by the inner use, so one cell had two
names, and a function that handed a new list to a captured function that stored it in a cell, and
answered it, said they were two (`run/FreshHandedAndAnswered`).* A `fresh` root has no value and no layout: it exists as atoms.

**A fact about a cell is decided at publication** (*amended 2026-12-08, #2841*; `Frame.finish`,
`supplyOf`, `FnDraft.given`). `escaped` says the body let the cell escape anywhere in it, not before some
point of the walk. So every fact a contract publishes about a cell the body made — that it is `fresh`,
that it escaped, that a cell keeps it — is decided at publication, from the whole body, never where the
walk first noted the cell: the result's sources (`finish`), the renewals (`publishRenew`), each path's
renewals (`publishPaths`), what the body hands a function (`Fn.supply`), and whether a construction a send
gives up holds only cells the body made and let go nowhere (§6 rule 13, *A message a command builds*,
`sendsBuilt`). The walk keeps the atoms it hands a function at each slot, and those a send hands the
runtime, and `finish` names them there, after the last escape the walk notes (`readersHeld`); the other
sources of a supply (a parameter, an answer, `outside`) are no fact about a cell the body made, and are
the walk's. A `decoded` source (§6 rule 14, *A decoding run of a parameter's schema*) names a cell the
body made as a `fresh` one does, with its escape bit in `p`, so it is named at publication too
(*amended 2026-12-10*, where the rule of #2840 met this one). *Before, a supply's `fresh` source kept the bit the walk saw where it handed the cell: a
body that made a list, handed it to `g`, offered it to a `Queue` after and answered `g`'s answer
published the list as not escaped, and a caller that handed `λx → x` wrote the answer in place while the
queue held it; `browser-inline`'s build printed a stale record (`run/SupplyEscapesLaterLive`,
`browser/inline/RecordSupplyEscapesLaterLive`; their dead twins, which let a copy escape).*

The site `k` is canonical, so the rounds of a recursive group settle (`freshId`, `Mod.siteId`): a cell the
frame made is named by the instruction that made it and the entry; a cell a callee made is named by the
call and the callee's site; a cell of a callee whose contract is a **draft** (a member of the group in its
rounds, a local function in `solveCodes`' rounds: `Mod.drafts`) is named by the call alone, which bounds
the names of a recursion by its call sites. A local function's contract from an earlier walk of its
declaration (a round of the declaration's group) starts the next walk's rounds, and is a draft while they
run too: read as a finished contract, the cells of its own recursive call had new names in each walk, and
the group never settled (`TailModConsBranches.chunks`, 66 walks; research report 138). Collapsing two cells into one name is on the pessimistic side.

**A draft's cell at one entry is named by that entry** (*amended 2027-01-01, #3083*;
`Frame.draftName`). A site `fresh(k)` of a draft that stands at exactly one of the draft's result
entries is named by the call and that entry; a site that stands at two or more, or at none (one the
draft only hands a function, a decoded one, a cell row's contents), is named by the call alone, as
before. The map from a site to its name is a function, so a cell with one site in the draft has one
name here, and two sites share a name wherever they share an entry or both stand at several: the
naming only merges, the pessimistic side. A site the draft puts at two entries keeps the call's one
name at both, so a cell at two places is still one. The names of a call are bounded by the result's
entries, and the rounds join their contracts, so they still settle. A site's set of entries could name it
too, but a recursive type's many entries made the rounds of `run/RecursiveTypeOfCellsCopied` pass their
budget; one entry is the bound. *Before, every cell of a draft call was one name: `repeatStep n model =
if n ≤ 0 then model else repeatStep (n - 1) (step model)` answered its new board and the new rows of it
under one name at `.board` and `.board[*]`, as one cell at two places, and the entry refused `update`'s
in-place toggle of the model's board (the first-time-user study's `recDraft`;
`browser/inline/RecursiveStepBoard`). Its live twin, whose `step` answers one row at two places of the
board, is still refused at `.board[*]` (`browser/inline/RecursiveStepBoardLive`).*

A worded row's new cells are one site, `0` (`Check.wordedContract`), but where the row says `exclusive` or
makes a cell's handle (§6 rule 10).

### 4.3 The frame's own cells

A root the frame made has an **own atom** at an entry whose kind has one (`REntry.hasOwn`): `own`, a cell
the frame made; `derived`, its own cell or those of the run (a prepend that may answer its base's array);
`version`, the new name of cells a callee wrote and answers; `taken`, an element a trusted loop took out.
`alias` has none: the location is its run (a call's result; the fresh cells of the callee are `fresh` roots
in the run). In the contract, an own atom of `own` or `derived` is `fresh(k)`; an own atom of `version` or
`taken` is the sources of its run, never `fresh`: it names an array that exists (`atomSrcs`). A frame's tests
read a `taken` entry's run but for the atoms of its list's own root (§6 rule 10, *A taken element holds
what its list's element held*; `REntry.own_n`). Only at a call that meets the row's obligation, which the checker
checks (§6 rule 10, *The obligation of a taken row's caller is checked*, amended 2026-12-24): at any
other call the whole run is read. That the taken element is apart from every other position is the row's
own word. It is not checked: a platform's `taken` is trusted (§6 rule 10, *The words are trusted*, amended
2026-12-25).

### 4.4 Duplicates: `twice` and `linear` are derived

A **summary** location names the cells of many positions (list elements, a deep level). One cell at two of
its places cannot be seen by atoms alone, so it is a fact of the entry: `REntry.twice`, and `Src.twice` in a
contract. It is derived in **one test**, `partDup`, where a run is built from parts: a part that holds a
cell an earlier part holds (`dupOverlap`). Every test of a set of runs for one cell in two of them
(`partDup`, `deriveLinear`, `finish`, `operandLeaves`, `runsApart`, `expandSrcs`) is `runsShare` when
the set holds more than 64 atoms: the same answer as the test of every pair, in time about linear in the
atoms (§8). Two overlapping atoms are two cells only when they were read
through two **apart parts** of one root the frame made that holds each cell once (`viaApart`: the same
`via`, `linear`, and two parts with different entries or incomparable paths). An atom records the part it
was read through (`Atom.via`, `via_path`, `via_e`, set in `copyAtoms`), so two reads of one part of a list
the frame made — `[ a, a ]` with `a` read out of it — are one cell. `leavesOwn` applies the test to
the parts of a construction and the entries of one part; `listOf` to the items of a literal; `expandSrcs` to
the sources of a result entry; `finish` to the result's entries. A `twice` entry keeps its claim; its parts
are not apart (`rootLeaves` reads a part of it as all of it), and a callee that writes it is refused
(`demand`, cause `element`).

**A worded row builds no run** (research report 156, #2557). A row is not walked (§6 rule 10), so no part of
its result is tested against another, and nothing derives that a cell is at one place of a summary location
of its result: `(a) => [a, a]` is as true of `stored a → fresh List a` as `(a) => [a]` is, and the words say
no count. So each summary location of a row's result that holds a cell is `Src.twice` (`Check.wordedContract`),
unless a word states the positions of what it puts there (`Check.statesPositions`, which the marker and
the safe-build check of §9 both read, so the two cannot read the list below two ways):

- `returned`, `builderdone`, the list of `prepended` and the elements of `copyof` and `concatenated` put a
  location of a parameter at the result's location of the **same place**: the result there is the parameter's
  own positions (`returned`, `builderdone`: "the same cells, children and κ", `ownership-v2.md` §2.13.6), a
  copy of them (`copyof`: "a fresh copy of … storage", `language.md` §5.4; `[*] = π₁[*]`), or two lists one
  after the other (`concatenated`, `prepended`). A cell at two of those places was at two places of an
  argument, which the apart-arguments rule refuses at the call;
- `stored` beside a `written returned` parameter is one write at one position of that list (`put`, `push`,
  `set`, `insertAt`, `focus`'s stored answer: "stores parameter 3 into `[*]`, computing κ by §2.9 at every
  store"), and the first parameter of `prepended` is the one item in front. Each puts the location at the
  result's element location or below it, nowhere else. "That list" exists only where the row writes one
  list and answers it: exactly one other parameter is `written returned`, it is a list at its root (its
  place has an element step: a `sequence`, `List` or `Builder`), and so is the result. The stored value
  (or the callback's answer, or `prepended`'s item) is an element: its type is the element type of the
  result and of that parameter. A value of another type is put below an element, inside a container no
  word names (`l.push([a, a])` for `stored List Int` into a `List (List (List Int))`), with no count: it
  is at every element location, never at the one its label path names (`intoElems`), and `twice` there.
  `stored` is "a value retained at the result's `[*]`" (`ownership-v2.md` §2.13.6), and `written` is a write of the parameter's own storage at `ε`. Where
  the `written returned` parameter is no list at its root (a record, a tuple, `Maybe`, a scalar, a type
  variable), the row writes no list that a word names: `written returned { items : List a }, stored a →
  { items : List a }` writes the record's own storage, and no word says that the item goes into `items`,
  or how many times. Where two parameters are `written returned`, it can write two lists. Where the result
  is no list at its root, it has no `[*]`, and the row puts the location at every location of the result
  (`intoElems`): a placement below another place. Each of these is `twice`. *Before research report 157
  the marker read `stored` beside any `written returned` parameter as one store, at any location of the
  result, and the safe-build check read it at element locations only: the check panicked on such a row
  (#2559, `run/WordedStoredRecordDest`). Both read a store beside a `written returned` `Int` as one
  (`run/WordedStoredScalarDest`), and a value of another type at the element by its label path
  (`run/WordedStoredBelowElement`): each wrote in place while a copy the words did not count was read;*
- `exclusive` says outright that each new cell of the result is at one place.

Any other placement states no count, and is `twice`: `stored` into a new list, `fresh` without
`exclusive` (a row of no parameter that answers one new record twice), `elementof`, `taken`, `aliased`, a
parameter with no word, `unknown`, `Record.copy`'s values, a word that puts a location below another place
(a wide parameter over the result's parts), and every location of the pessimistic row (`undescribed`). A
walked body is not affected: its contract's `twice` is derived by `finish` from the runs its walk built, and a
caller of a function that calls a row reads the row's `twice` there as at any call. A row that states
positions its JavaScript does not keep (`copyof` answering `l.concat([l[0]])`) is a false row, as one that
leaves out a word is (rule 10). *Before research report 156 a row's result was read as holding each cell once:
`gg (dupW r)` with `gg list = case list of [ b, …rest ] → …` wrote `b` in place while `rest` held `r`
(`run/WordedStoredTwice`; the safe twins over the rows of `core/` are `run/WordedPositionsApart`).*

`Root.linear` says that no cell of another root is at two places of a root the frame made. It is
three-valued (`Frame.Linear`): `undecided` until `deriveLinear` ran, the one writer. A reader that meets
`undecided` reads it as `no`, and safe builds assert that none does (`isLinear`). For a literal the frame's
atoms decide. For a call's result the callee's claim (`!Contract.nonlinear`, derived in the callee's
`finish` from its own atoms) is taken **only as far as the callee could see**: only when the arguments are
apart (`argsApart`: a contract is written for arguments of which no cell is at two places, and where that
does not hold every summary entry fed by two sources, or by an answer that can hold a cell the holder handed
on (`SrcState.handed`), is `twice`, and the result is not linear: an answer that holds none holds cells
the function made in its run, which no two runs share, captured cells, which are `twice` already, and
cells outside the frame, so a cell at two places of the arguments is at no two places of it; research
report 143), and never for an entry that holds the **answer of a function parameter**, which the callee's frame
saw as an opaque root: a pair of entries with one is tested by the caller's atoms (`apply`,
`deriveLinear`'s `answers`). Within one summary entry, two sources are tested as atoms, with one named
exception (`alternatives`): the answer of a function `g` and a parameter location the callee hands `g`
`free` are alternatives, because a cell handed `free` is read by the callee no more, so it is in the answer
or it stays, never both (the `taken` rows of `core/`).

**The claims of a call whose arguments are not apart** (*added 2026-11-27, #2657*;
`Frame.argsDuplicated`, `holdsDuplicated`). Where the arguments are not apart, the callee's claims
fail only through a cell that is at two places of them: a cell at one place of the arguments is put
at a location of the result as many times as the callee's walk puts that one place there, which its
claims count, whatever the other arguments hold. A cell the callee made, or that a function argument
made in one of its runs, is no cell of the arguments (no two runs share one, above). So the call
names the cells that can be at two places (`argsDuplicated`): every cell of an argument that cannot
say its own parts are apart (`partsOf` fails, or `argsSplit`), and every cell of two parts that can
hold one cell (`dupOverlap`); and a result entry is read as before (no claim: `twice` where two
sources or an answer that holds a handed cell feed a summary entry, and tested by its atoms for
`linear`) only where one of its atoms can be one of those cells (`holdsDuplicated`, two atoms outside
the frame read as one), or where one is the answer of the frame's own function parameter, an opaque
root whose atom names none of the cells it was handed (a duplicated one among them: `List.map [ l, l ]
g` with `g` a parameter). The atoms of an entry name every other cell it can hold (§2), so an entry none of
whose atoms is such a cell holds each cell of it as the callee's claims say; the result is `linear`
where the callee is not `nonlinear`, and its other entries are tested by their atoms. Past the budget
every entry is read as before. *Before, one cell at two places of an argument took every claim of the
call: a fold over a list in which one subscription's tap was at two places (`Sub.batch [ sub, sub ]`)
answered a dictionary whose lists, each a list its callback made in a run, were `twice`, and a write
of one was refused `element` (`browser/inline/FoldRight`, `DictFoldLeft`, `DictFoldRight`).* Those
pages were refused `disjoint` too, by §3.4's wide reading of the fold's accumulator, a type
variable of the fold: §3.4's amendment of the same day, *a walked body's own type variables*, reads
it at the same place.

**The parts a location's cells come from** (*amended 2026-12-28*, #3286, #3287;
`Frame.DupArgs`, `fromArg`). A cell at two places of the arguments is at two places of two parts of
them, or of one. The parts are the ones `argsDuplicated` tests in pairs (`partsOf`): each item of a
construction, each argument that is no construction, and the whole of an argument that cannot say its
parts are apart, which holds each of its cells at two of its own places. A result entry that can hold
such a cell keeps the callee's claims as well where it holds the cells of no two parts that can share a
cell, and of no part of the second kind. Each such cell then reaches the entry through one part only,
at the places it has there, as at a call whose arguments are apart, and the entry is read as there: its
sources tested as atoms, with their alternatives, and the claims of the callee. That holds where the
set of such cells is too large to name as well (a set of more than 64 atoms, which the entry is not
tested against): which parts share a cell is then known by the linear test of each two (`runsShare`),
made when an entry first asks, and a set of more than 64 parts says nothing. A single entry asks
nothing, and its expansion notes no parts. The expansion of the
entry says which parts it read, apart from its atoms, which name one cell the same way through either
place (`w.sparks[*]` through `w.sparks` and through `w`): each read of an argument of the call — a
source of the callee's contract, or one of a function's answer that the callee hands it at a parameter
— names entries of the argument's own layout, as its atoms are read, and reaches each part that the
walk of the argument at those entries meets: a construction's kid at its entries below them, and every
part below a kid that has no projection or another place. A capture of a function reaches the parts of
the function value, and a decoding run of the contract the parts of its argument (a decoded cell that the call's run
makes is a new root of the call, one of no part). A read it cannot follow to the
call's own arguments (a lost answer, the frame's own function's, a function held in a value, another
use's arguments) says nothing, and the entry is read as before. *Before,
every source of such an entry counted: a fold over `w.sparks` whose accumulator is `w` and whose
callback answers the accumulator alone answered `w`'s sparks `twice`, and a write of one after it was
refused `element` (`run/FoldAccHoldsList`; the live twin, whose callback answers the element too,
`run/FoldAccHoldsListLive`). So was a map whose callback captured the list it maps and answered only
what it was handed, a copy of the element folded over that list (`run/FoldInnerCopyApart`; the live
twin, which puts one ball's list in every answer, `run/FoldInnerCopyApartLive`), and a fold whose
accumulator, a tuple, holds a record whose list the folded list's elements share, and whose answer's
first item holds only the elements (`run/FoldAccTupleApart`; `run/FoldAccTupleApartLive`), also where
the record's balls have so many fields that the shared set is too large to name
(`run/FoldAccTupleWide`; `run/FoldAccTupleWideLive`). The record `copyTo` sets in
`run/ListGetSetShared` is its own, and the tuple `otherField` updates in
`ownership/BesideTupleHelper` shares its list only in the item not written.*

**A part of a root that is not linear** (*amended 2026-12-28*, #3300; `Frame.partApart`). A root the
frame made that is not `linear` holds a cell of another root at two of its places, or does not know that
it does not; a part of it read as an argument (`partsOf`) took that for the part, and every cell of the
part was at two places of the arguments. The part holds only its own entries, so the test is made again
on them: where none of them is `twice` and no two of them can hold one cell (by their atoms, which name
every cell an entry can hold), no cell is at two places of the part, and it is one part, its parts
apart, as a part of a linear root is. A cell at two places of the root, one of them in the part and one
outside it, is at one place of the part. The atoms keep the root as their `via`, and `viaApart` reads
its `linear`, so the part tested against another part of the root, or against the root, still finds the
cell they share. *Before, a function that answered a ball, the world and the signals, where a signal held
`Record.copy ball` and so the ball's list, answered a root that was not linear; a fold's callback that
pushed the ball onto its accumulator then read every cell of the ball as at two places, the ball's
fields among them, and a write of each ball's field after the fold was refused `element`
(`run/SignalCopySharesList`, with §6 rule 8's *The claims, where the list names the locations*). The
writes that a signal sees stay refused: a push onto the ball's list, which the copy shares
(`run/SignalCopySharesListLive`), and a write of the ball where the signal holds the ball itself
(`run/SignalHoldsBallLive`).*

**Two readings through a later root** (research report 159, #2564). An atom records the first root the frame
made that it was read through (`via`), and two of its readings are two cells where that root holds each cell
once and they were read through two of its parts. A cell can then go through a second such root: a call's
answer (`balance`'s, in a red-black tree's `insert`) that holds the answer of an earlier call (the recursive
`insert`) at two of its entries, one in each arm. The second root's claim (`linear`: no cell is at two of its
entries) says that its two entries hold two cells; but the atoms copied there name the first root, at one of
its entries, so they were one cell, and the tree's deep level was `twice`. So an atom also records the last
root it was read through and the entry (`Atom.via2`, `via2_e`, `copyAtoms`), and two readings are two cells
where that root holds each cell once and the entries differ (`via2Apart`, read by `viaApart`). Each root's
claim is about its own entries, so either one tells the readings apart. A part and a part below it in one
entry are not told apart by the later root (the pessimistic side). The linear-time duplicate test (§8) keys
its tables by the first root alone, so where an atom of another key that it finds is apart from the atom by
the later root, it compares the atom with each atom of its group (`TablesShare.all`): the answer is the test
in pairs', as before. *Before, a value taken out of a dictionary that `insert` built was refused (`element`),
in a tree of a user's own type as in `core/`'s `Dict` (`run/TreeInsertRebalanced`; the live twin is
`run/TreeInsertShared`).* What it does not cover: `core/`'s `Dict` read by a caller at an instance of `Dict k v`
(`Dict Int R`), whose deep level the call map reads through the type variables as `Loc.all` (§4.1); every
value of such a dictionary is still at both levels of the caller's reading.

**The parts of a list pattern are apart** (research report 154, #2548). A list pattern `[ p₁, …, pₙ, …r ]`
(the spread anywhere, or none) binds the items at n distinct positions of one list and, through its
spread, a view of the other positions. Where the list holds each cell once, no cell is in two of these
parts: an item is the cell at its position and the cells below it, the spread the cells at the other
positions and below them (and the list's storage, which no item is). The list holds each cell once where
the scrutinee is a part of one root N that is

- a **parameter**, by the apart-arguments rule: a callee's contract is written for arguments of which no
  cell is at two places; a caller reads its claims about the answer only where that holds (`argsApart`),
  and a callee that writes a summary location of an argument that holds a cell at two of its places is
  refused at the call (§5, test 1). A parameter that a holder hands the function's own answer (a
  fold's accumulator) holds each cell once by §6 rule 8 (*One cell at two places of the answer*, *A
  question in work is one part of the answer*); or
- a root the frame made that is `linear` and has no `twice` entry.

Then each part is a value that carries the match and its position (`Node.pos`, `Frame.listParts`), every
atom of it carries them too (`Atom.pos`, set where its leaves are read and kept by `project`), and two
atoms of one match at two positions are two cells: `overlap` says no, so the four tests of §5 and the
duplicate test above treat them as apart. A match is one run of the binding in the walk (`Check.Mod.
next_match`), not the instruction, since a body can be walked more than once; atoms of two matches are
compared as before. A part matched again by an inner pattern takes the inner match's positions and gives
up the outer one's (the pessimistic side). A scrutinee of any other root — the answer of a function
parameter, a capture, a cell a callee made, `outside` — or of a construction or a join carries no
position. A set of atoms with positions is tested in pairs (`shareWith`): the tables of `runsShare` keep
two atoms of each path by their `via` alone. *Research report 153 §5 and a blind round (#2548): a walk
`[ b, …rest ] → loop rest (List.push acc (write b))` was refused, `disjoint`, as was `rest ++ [ x ]`
(`twice`): `b` and `rest` read one summary location, and no atom said at which position.*

**The parts of a constructor pattern are apart** (research report 158). A constructor pattern `C p₁ … pₙ`
(n ≥ 2, a constructor with a row) binds n arguments of one object: where the value holds each cell once,
no cell is in two of them. Each is one location of the value's layout, but in a recursive type two
children (`Node k v l r`'s `l` and `r`) read one deep level, so only a position says they are two. So under
the same condition as a list pattern's (the scrutinee is a part of a parameter, or of a `linear` root the
frame made with no `twice` entry: `listParts`), each argument is bound at a position of one new match
(`bindPattern .ctor`). A scrutinee that carries a position already, a part of a list pattern's match
(`[ Rose l k, …rest ]`), keeps it and starts no match: its parts are apart from the list's other parts by
the outer match, which an inner one would give up (`ownership/CycleLinkReadAfter`'s walk).

**One value of a join at a time** (research report 158). A contract says it is `nonlinear` where a cell of a
parameter can be at two locations of its result (`finish`). The result is a `join` of the values of its
`case` arms and its return points, and a run answers one of them: a cell at the entry level in one arm
(`Leaf → Node x Leaf Leaf`) and at the deep level in another (`Node v l r → Node v (go l x) r`) is at one
place of each. So where the runs of the merged result say a cell is at two locations, and the result is a
join, each of its values is tested on its own (`atTwoLocations`, joins nested to depth 8; deeper, the merged
runs, a superset of each), and the contract is `nonlinear` only where one of them has a cell at two
locations. A location's own `twice` (one cell at two places of one summary location) is read as before.
*Before, a recursive insert into a tree was `nonlinear` because its argument was at the root in one arm
and below it in the other; its caller then read the deep level as `twice`, and a write of a list the tree
holds was refused (`ownership/ReturnedKids`, `LevelFresh`, `FoldLevels`).*

**One constructor of a value at a time** (*amended 2026-12-28*, #3299). A value at a position that is no
summary (no element step and no deep level on the way, `Loc.Entry.single`) is built by one constructor of
its type. So two locations whose paths part there, below two constructors (`status#Editing.0.title` and
`status#Saving.0.title`), are never both in one value: a cell at both is at one place of each value
(`Loc.exclusive`). Where every pair of the result's entries says that a cell can be at two of them, the
entries are read again as the tree of their paths (`Frame.runsTwice`, `twiceBelow`): at each location,
the entry there and the locations below it can share a cell, but two locations below two constructors
of a position that is no summary are no pair. The contract is `nonlinear` only where a pair that one
value can have shares a cell, and `paramOwn` does not count, as another holder, a result entry that no
value has with the one asked. Two arguments of one constructor, two fields, and two items of a list
(whose position is a summary: `items[*]#Editing.0` and `items[*]#Saving.0` are two items of one list)
are pairs, as before. A tree deeper than 64 labels is read below that depth as one level. *Before, a
helper that took the change to apply as a function (`updateForm : (Form → Form), Model → Model`, which
puts `Editing (transform form)` back in one arm and `Saving (transform form)` in the other) answered,
once its caller applied it, each of `form`'s cells at both constructors: the function parameter's
supply is one for its two calls. The caller was `nonlinear`, and every write of the form in place was
refused at the entry (Conduit's `Editor`; `browser/inline/UpdateFormTransform`; the live twins
`UpdateFormTransformLive`, two fields of one model, and `UpdateFormListLive`, two items of one list).*

## 5. The write rule

A write of the atoms W at time t is accepted when (`demand`, `finishDemands`):

1. **permission**: no atom of W has root `outside`, `capture` or `answer` (a function parameter's answer is
   never the frame's own, but where the frame's caller judges that what it hands there answers its own:
   §6 rule 8, *A write of what a function parameter answers*), and W is not a `twice` summary location written by a callee. A function value
   that writes below the location a callee hands it (a whole list, whose elements it writes) writes a
   summary location where the written one is one, though the handed one is single (`OwnSink.atoms`;
   research report 154: `app [ r, r ] λl → …` wrote `r` at two places, `run/PatternPartsHanded`);
2. **no other operand**: no other operand that the operation reads or answers reaches W (`otherReaches`). A
   callee that answers a parameter location holds its cells in the result: where it writes the same cell
   through another parameter, the answer is the written cell, so the location is an operand of the call
   whether the callee reads it or not (`Contract.flag_a`, §11). Another
   location of the written operand itself, when the operand is a part of one root N, is another place of N:
   its cells are apart from W when N holds each cell once — a parameter by the apart-arguments rule, a root
   the frame made by its own `linear`, never the answer of a function parameter. A location of the operand
   that the call map cannot place (`Loc.all`: a deep level whose region the signature reads with a type
   variable) is at every location of the signature, the written one and each other the callee reads or
   answers: it is another place of the operand wherever another location has a flag, apart from W only
   when the operand holds each cell once (`valueApart`) and the location holds no cell at two of its places
   (research report 148: it was skipped as the written location itself, and `T xs [ T xs [] ]` handed to a
   callee over `T a` that wrote the entry level and read the deep level was accepted, `run/CycleVarOtherPlace`);
3. **no escape**: no escape whose context is compatible with the write's overlaps W. An escape owns a copy
   of its atoms (`esc_atoms`), and where the answer of a function parameter escapes, so does what the
   function was handed (`Answer.base`, in `noteEscape`): the answer can hold it;
4. **no later read**: no read at a time after t, in a compatible context, reaches W (`useReaches`).

**Theorem.** If the four tests pass, no live reference reads the old value, and the in-place program prints
what the copying program prints. Argument: every cell the frame can observe is an atom of some root (§2);
every consumer records a read of every atom it can observe (`readAll`, `readBy`, a list pattern, the
frame's result); every holder the walk does not follow records an escape of every atom it can hold (§3.2,
§6.10), and so does the default that a holder hands a function's function parameters (§6.2) and a value
that a lowering keeps beyond the call that made it, which the lowering names (§5.3, §6.14); a
write by a callee is a demand at the call (§6.2); and every call into the program's code that no walked
body makes — by the markup runtime, the entry's runtime, derived code, a schema's compiled workers, host
JavaScript, or a callee of `core/` or a platform — is in the list of §6.14, each with the rule that
applies it: as a call where the program hands the caller what it calls the code with, or as a function
in the default location (§6.8), which writes nothing. The list is derived from where the backend emits
and roots code, and safe builds check that every instruction that names code in an emitted declaration
was walked (§6.14, §9). So an observation of W after t is a read after t, an escape, or another operand
— each refused.

*Research report 170: the theorem named two callers of this kind (the rows of markup, the record of an
entry), and a schema's print worker, a third, called a `via` function that no walk read. It was the
third time a hand-written list of these callers proved incomplete (markup rows and keys, report 121; the
entry's functions, reports 121 and 122). Report 129 found a fourth, host JavaScript in a `--library`
build.*

### 5.1 New names

Where a callee writes a location and answers it, the result's location is a new atom (`version`), and the
old names carry the time of that call (`Atom.dead`, `oldNames`). The holder of the new name is no reader
of the old value for a write at that time or before (`isOld`); for a later write it holds the same cells.
This is what makes test 4 one test with no definition points (report 111 §3.10).

### 5.2 Grounds

A line says what its acceptance rests on (`groundOf`): `fresh`, a cell the frame made; `call`, a callee's
contract; `param`, the caller's hand. A `fresh` root's ground is `call`.

### 5.3 One clock

Every read, write, escape and new name has a time from the walk's clock (`timeOf`), which advances with
the walk in the order the emitted JavaScript evaluates (`language.md` §6). An instruction number is never
compared for order.

The clock orders one call of the code. It says nothing of a value that one call makes and a later call
reads: a value that a lowering or a runtime keeps beyond the call that made it. The walk sees a value
made on each call; the program reads, at a later call, a value an earlier call made, and possibly wrote.
So such a value is a holder the walk does not follow, and **it escapes where it is made** (§6.14, *What
a lowering keeps*): every write of it, or of a cell it shares, is refused by test 3, at any time of the
walk. The clock is never asked to order two calls.

*Amended 2026-12-12 (#2975):* a call here is each evaluation of code that the lowering makes of the
function. A lowering that evaluates one function's values in several pieces of code (the binding
entries of `inline`, each run when what it reads is written) evaluates the function's `let`s in each
of them; a value that it computes once for several of those pieces, or in one pass for a later pass,
is kept beyond the evaluation that made it, as a value one call makes is kept for the next.

**A return point is a time of its own** (*amended 2026-12-10, #2866*; `Frame.walkBody`). What the
frame's caller reads after the call is read at each return point: what a call left in a parameter's or
a capture's cell (§13 item 7) and what a fiber's reader holds (§13 item 12). Those reads come after
every operation of the body, so the end of the body is a new time, after the last operation. `timeOf`
gives one time to the operations of one instruction, and the end of the body was read at the body's
instruction: where the body is a call (`f c k = List.push (store c [ 1, 2 ]) k`), the call's write and
the read of what `store` left in `c`, which is the written list, were one time, and test 4 reads only a
time after the write. The write was accepted, though the cell held the list it wrote; bound to a name
first (`a = store c [ 1, 2 ]`, then `List.push a k`), the body was a `let`, the end another time, and
the write was refused. It held for a parameter, a capture of a lambda or a local function, a callee's
store by `Ref.set`, `Ref.update` or `Ref.modify` through any number of callees, and a list, a record,
a `Dict` or a `Set` in the cell (`run/StoredParamCellAnswered` and its live twin,
`browser/inline/StoredParamCellAnswered` and its live twin). An early return (`?`) is the instruction
of the `?`, which is no operand of it, and so a time after them already. The same tie had hidden two
judgments that now read the return point as later: a function parameter handed the contents of a
parameter's cell is handed them `held`, not `free`, where the cell is read at the return point
(`apply f c = f c`); and a write by code that a callee may run no time is refused where the version
keeps the old contents for the way with no run and the return point reads them (`spinAll r =
List.foldl … λ_ _ → Ref.update r …` in `run/CellFixedPointRunsLive`). That is a precision cost: the
write and the old contents are on two ways that exclude each other (#2873).

**Two events of unknown order never share a time** (*amended 2026-12-18, #3020*; `Frame.freshTime`).
A tie of the clock is read as one chain of program order. Three judgments read it so: a write of an
old name at or before the time a store gave the new name is one the new name holds as written
(`isOld`, §5.1; `staleAt`'s `named`); a read at the time of a write is no later read of it (§5 test
4, `u.at > d.at`); and a write at the time of a park is neither before it nor after it (§13 item 11,
(B)). Each is true of the records of one operation, and false of two events whose order the walk does
not know. So the rule: **two events whose relative order the walk does not know never share a time,
and are never read as one chain; where the order is unknown, every order is judged.**

*Withdrawn 2026-12-30 (#3341): the times of parks and of the runs of writers and readers below, and
the class of four holes after them, went with §13 item 12 and item 11's cell half (§13 item 14, *What
goes*). The rule above stands for the records the walk still makes.*

- **A run of a writer or a reader** (§13 item 12) takes a time of its own at each switch point, each
  return point, each played park and after the call that made it (`runWritersFix`, `freshTime`): later
  than every record before it, and every record after it is later again, at any instruction. Two runs
  at one point can come in either order, and the fixed point of item 12 (b) runs each again after
  every run that changed a cell, so each order is walked one run after the other: where `A` writes the
  contents in place and stores nothing back and `B` renews them (`Ref.update`, `Ref.modify`), `A`
  before `B` is `B`'s read of the written contents, a later read (refused); `B` before `A` is `A`'s
  write of the name `B` gave, which the later read of the cell reaches (refused). A store-back thus
  takes in as written only what its own chain wrote, since it reads what it renames at its own time:
  another chain's earlier write is a write that read sees. Before, every run at one point had the
  point's time, and one call that made two writers of one cell (`Task.race`, a helper that spawns
  both, nested helpers, a method, a lambda applied at once, a callee that spawns the caller's two
  closures) had the renewing run take in the other's push: accepted, in place `1,2,6` where copying
  prints `1,2` (blind round IM). A writer made by the call runs after the call's renewal and after
  the time `afterPlays` reserves (§13 item 11, amended 2026-12-17), so what it stores back still
  takes in the call's writes.
- **A run and the code after it.** The code after a switch point runs after the writers there: the
  next record ticks, whatever its instruction, so the call's own reads, writes and renewal are later
  than each run. Where writers run at a switch point, its park takes the switch point's time and each
  run a later one, so a run's write is after the park for the frame's moments, not of its time.
- **A later park of the same call reads what the earlier ones left.** With the runs at times of
  their own, a writer's run at a later played park of one call comes after its run at an earlier one.
  A park's state names each cell as the callee saw it (§13 item 11, (F) 4, `keep_names`), and the
  value it joins is the cell's value at the call (C 1): a name that the writer's store-back at the
  earlier park renamed was unrenamed there, and the later run read its own earlier write as written
  (`forkRecord r w = (Task.spawn w; Task.sleep d; Ref.set r …)` beside `w`'s `Ref.update r λo → { o |
  … }`, `run/CellWriterBeforeRenew`, refused by the first build of this amendment). So where a played
  park names no write before it (no `wrote`, no `stale` source), each name the cell now holds old is
  old in the state from the same time, and so is each in the value joined after the plays (`oldAsIn`):
  that value is the way on which the writer did not run, and a write of the name at or before its
  store-back is the store's own or one its read saw.
  *Amended 2026-12-18 (#3022): only a name this call's runs made old, and only that name.* The
  bullet's "each name the cell now holds old" was broader than its argument, which is about one
  name: a name that a store-back of a run of this call (a writer's or a reader's at an earlier
  played park, or a function the call runs within it) made old, read in the value on the way where
  that run did not happen. A name the cell held old before the call is no such name. After an `if`
  or a `case`, the cell holds a name live from one arm and the same name old from the other arm,
  where a renewal made it old (`Ref.update`, `Ref.modify`, a helper that renews); the two are two
  names, one per arm's context (`sameName`, `Atom.ctx`). The kill and its read are in the other
  arm, so no read of the first arm's way stands for it. `oldAsIn` took every name the state held
  old and matched it by its cell alone (`root`, `path`, `e`), so it made the live name of the first
  arm old from the other arm's time: the state of the call's later park became the cell's latest,
  and a write in place in the first arm, with nothing stored back, was excused (`if … then _ =
  List.push (Ref.get c) 5 else Ref.update c push`, then `g c (λ⊤ → 0)` where `g` parks, forks its
  function, parks and joins: in place `1,2,5`, copying `1,2`, code reader CR51; also with
  `Ref.modify`, a record's field or slot, a `case` with a renewing helper, a forked writer of
  another cell, a callee with one park, and a page). So **a name is old in the state, and in the
  value joined after the plays, only where a run of this call made it old: its `dead` is later than
  the call's time before its plays (`Play.since`), which only the runs of the call at played parks
  (each at a time of its own, `freshTime`) and the functions it runs within it can give; and only
  the same name is made old, with the same reading and the same arm's context (`sameName`).** Both
  uses of `oldAsIn` read it so: a later park's state, and the value joined after the plays.
  `run/CellOldInOtherArm` and its live twin, `browser/inline/CellOldInOtherArm` and its live twin.
- **A writer the call makes runs only after its fork** (§13 item 11, (C) 5): not at a park with no run
  or fork before it (`Play.writers0`). With one time for all, a run there was harmless; with a time of
  its own, its write was read by its own run at the later park, at which it did run.
  *Amended 2026-12-18 (#3023):* the run at such a park takes the count of the writers made before
  the call as a bound (`runWritersFix`'s `upto`). The first build hid the others by shortening the
  frame's list of writers for the run and restoring it after: a store the walk holds, whose length
  §9's safe build tests never to fall (`heldGrew`), so a large frame panicked in the safe build where
  the fast one refused, the held bytes were short while it lasted, and an error inside left it short.
  No step changes a store's length to change what a callee sees. `run/CellWritersBeforeCallPark`.
- **The other operands of a call's write are judged at the call's time before its plays**
  (`DemandIn.others_at`), as #3015's amendment says; the writers that run at a played park now take
  later times, and the call's writes after them. And a closure the call forks whose every capture is a
  writer the call made, and which keeps none, is no other operand of the call's writes: it reads the
  cell where it runs, at a park after its fork or after the call, and is judged there (`runWriter`), as a
  writer's run judges such an operand. Before, only its run at a park before its fork, which renamed the
  contents at the call's time, let a callee that updates the cell in place and then forks such a writer
  pass (`cw c b = (Ref.update c push; Task.spawn b)`, the code review of this amendment).
- **The fixed point's state names no time.** A name that a run of this fixed point made old is old at
  the fixed point in the state the runs compare (`cellAtoms`): with a time per run, every round would
  be a new state and the runs would not stop short of the budget.
- **What keeps one time, and why.** The records of one operation (`timeOf`); a call's renewal and
  answer at the time of its writes' judgment (`holdTime`), which is the call's own chain; a play of a
  callee's moment (§13 item 11, (F) 4), whose order the moments name (`pre`, `Event.seq`,
  `PlayWrite.seq`, `readsWritten`) and which no rename of another chain enters, since writers at a
  played park now run at times of their own; a record update's and a construction's base names (`dead`
  at the update), one operation; a rename at a switch point (`renameContents`), which kills no name;
  and a return point, a time of its own already (above).

The class of four holes in a week: #3010 (plays at the call's time), #3015 (a store-back at the time
of the call's writes), #3020 (two writer runs at one time) and the code after a switch point at its
writers' time, which #3015's `afterPlays` covered only where a call played a moment.
`run/CellOneCallTwoWriters` and its live twin.


*Research report 133 §4, report 134: the `dom` lowering keeps a `let` that only its root reads from one
render to the next (`backend.md` §15.4, *The `let` rule*); the walk saw it made on each call of `view`,
and a push of it in place, which nothing read after in that call, passed the four tests. The next render
pushed onto the same array.*

## 6. The rules, one for each construct

Each rule keeps the invariants of §2. The argument is one sentence each.

1. **Bind** (`binding`, `bindPattern`): a binding makes another holder of the same value and reads nothing.
   A list pattern reads its list (`readsList`); its parts are apart where the list holds each cell once
   (§4.4, `listParts`); a pattern a row does not describe binds `unknown` over the scrutinee. *Invariant:
   the bound value's leaves are the scrutinee's part's leaves.*
2. **Call** (`call`, `apply`): the callee's contract says, per parameter location, read, answered, written, escaped,
   handed to a function; each escaped location escapes and each function handed flows (`flow`, which can
   escape a function's answer) **before** each written location is a demand at the call with the other
   arguments as operands, so a write is judged against every escape of the call; the result's entries are the contract's sources expanded to
   atoms (`expandSrcs`: a parameter source to the argument's leaves, `fresh` to a `fresh` root, `outside`
   to `outside_atom`, an answer to what the function there answers: of a join of functions, what each arm answers, each
   function and its captures one answer in work, `SrcState.visit`; #2588). A callee with no contract is unknown
   code (§3.2). A contract of another arity is a partial application: every value flows to `top` and
   escapes, and the callee is at `top` (rule 8's invariant). **A function that a holder runs is handed, at
   each of its own function parameters, a function in the default state** (`defaultParams`): whatever a
   holder's frame hands a function parameter is a value that no contract follows there, so it went to
   `top` (`mention`), and the default hands one too. So each such parameter is the default meeting its
   use: what the function hands it escapes, and a function that writes a cell after it handed the cell
   there (`Fn.rewrites`) is refused. This holds wherever the holder can run the function — it calls it
   (`Fn.called`), it loses it, or it is the default. Only a direct call, where the frame flows each
   argument to the callee's contract for it, hands a function parameter a known function. *Invariant:
   every cell the callee can hold or answer is in a demand, an escape or the result.* *Research report
   124 F2 and report 167: a function that hands a list to its callback and then writes it was judged
   only where it was called directly, and never where a holder runs it.*

   **A write before the escape** (*added 2026-12-11, #2949*; `Contract.flag_b`, `Frame.demand`,
   `escapesAfterWrite`). The order above, every escape of a call before its writes, is the
   pessimistic side: it reads a callee that writes a location and then lets it escape as one that
   lets it escape first. A walked body says which of the two it does. A demand of the body that an
   escape of its cells came before, on a run that can make both (§5 test 3, which refuses the write
   there), marks each parameter location it writes `B`, and so does a demand refused for any other
   cause. So a location with `W`, `E` and no `B` escapes, on every run of the body that writes it,
   only after each write of it: a run that let it escape first would have made the escape before
   the demand, compatible with it, and marked `B`; a recursive call is a demand of the body, after
   its earlier escapes. The caller notes the escape of such a location after the call's writes, not
   before. The escaped holder then holds the written cells, which the copying program hands it too
   (the callee's write made them, and the holder took them after), and every write of the caller
   after the call meets the escape as before (§5 test 3). A contract of words states no order: a
   row's locations are read in the order above. *Before, `Browser.Worker.program`, which wrote
   `{ definition | start = … }` and then handed the record to the host in a closure, refused every
   caller (`escaped`), and the platform built a record of its own (#2949;
   `browser/inline/WriteThenHost` and its live twin, a caller that writes the record after the
   call).*

   **A holder that loses it** (*added 2026-12-10, #2862*; `Frame.rewritesLost`). A holder that
   loses the function (`Fn.lost`), or holds it at another arity, and writes a cell after it handed
   the cell there (`Fn.rewrites`, or a holder above it that does, `Use.up_rewrites`) asks of the
   function what a holder that calls it asks, on top of what the default asks: the function keeps
   none of its parameters (`keepsOwn`); each of its own function parameters meets the holder's
   default with the write above it (`defaultParams`); and each function it captured meets the use
   the two contracts compose to, with the write above it (`flowCaptures`). At another arity no
   contract maps the holder's parameters to the function's, so a function that hands anything to a
   function is refused there. A frame that hands its own function parameter to such a holder says
   so in its contract: its draft takes `rewrites` on every path, the lost one too (`flowDraft`).
   *Code reader CR27 F1: the lost branch of `flowCode` returned before the check, and the lost
   branch of `flowDraft` dropped `rewrites`, so `hold g = (k = Just g; l = [ 1, 2 ]; g l; List.push
   l 7)` was accepted with a callback that kept `l` in a `Ref`, and `fwd g = hold g` published no
   `rewrites` (`run/RewritesLostLive`, `browser/inline/RecordRewritesLostLive`).*

   **A store between two of the holder's values** (*added 2026-12-19, #3035*; `Frame.keepsOwn`). A
   function keeps a parameter where it lets it escape, and also where it stores it in the contents of
   a cell: a renewal (`Contract.renew`) of a cell that one of its parameters reaches or that it
   captured, whose source names one of its own parameters, the answer of a function it is handed or
   holds in a value it is handed (which can be what the holder handed), or a cell at two places
   (`twice`, whose owner no source names). A store of a cell it made, of a value outside every frame
   or of one a decoding made keeps nothing the holder handed, and neither does a renewal that puts
   back at a location of a cell what that location held (`Ref.update st λs → { s | n = s.n + 1 }`:
   the source is the renewed parameter at the same entry). The function's own contract names no
   escape there: a caller that hands it the cell follows the store as a renewal of its own cell
   (`flowStored`, §13 items 3 and 9), and lets a value it handed there escape. A holder that hands the
   function two values of its own, one of them a cell or a value that reaches one (a cell and a list,
   `g c v`; a cell and another cell's contents, `g d (Ref.get c)`; a record of a cell and a list; one
   record of both), cannot be followed so by its caller: the draft names the holder's cells only as
   `fresh` sources, and the caller has no cell of its own there to renew. Whatever the holder does
   with them after the call that the store could change, it does by a write (a write of the list in
   place, a write of the cell's contents), and such a write of what it handed makes the draft
   `rewrites` (§6 rule 2, above); what it answers the caller reads through the same `fresh` names,
   where `flowStored` applies. So each judgment of `rewrites` (`flowCode` at a holder that keeps the
   function, `rewritesLost` at one that loses it, `handedBack` for what a callee hands back) reads a
   store as keeping, as it reads an escape. This is one rule for every function the holder cannot
   see: the frame's own function parameter, a capture (a parameter of the closure's contract, rule
   3) whether the closure calls it or hands it to a callee that runs it (`List.foldl`, `Dict.foldl`,
   `List.map2`, a helper), a partial of either, one held in a local record or tuple; evidence reads a
   renewal as keeping (`Check.Mod.edgeEffect`), and a function held in a value, in a cell, a `Maybe`
   or a record parameter, or answered by a call, keeps what it is handed (`callHeld`). The pessimistic
   side: `rewrites` is one bit for the draft, so a holder that writes anything it handed, after it
   handed a function that keeps anything, is refused, also where the cell the function stored into
   is never read again. *Before, only the escape flags were read, so `go g = (c = Ref.make [ 0 ]; v =
   [ 1, 2 ]; g c v; w = List.push v 9; …)` was accepted where the caller hands `setT c x = Ref.set c
   x`, `Ref.set` itself or a lambda, and printed `1,2,9/1,2,9` in place for `1,2,9/1,2`; so did a
   closure that captured such a function and handed it to a callee, and a frame that wrote a cell's
   contents in place after handing them to such a function beside another cell (blind round JK;
   `run/StoreBetweenArgsLive`, its dead twin `StoreBetweenArgs`, `browser/inline/StoreBetweenArgsLive`).
   A frame that hands a function it does not know a cell of its own and a value assumes the function
   may store the one in the other: its contract says what it handed (the draft's supply) and that it
   writes it after (`rewrites`), and the caller, which knows the function, refuses the frame's write
   where the function stores what it is handed.*

   **A capture of a named function** (*added 2026-11-27, #2657*; `Frame.namedCapture`). A call, in a
   lambda's or a local function's frame, of a capture whose local a `let` binds, with no parameter, to a
   reference to a top-level function (`fl = List.foldl`) is a call of that function's contract, as the
   reference itself is in the frame that binds it. A local is bound once, so every closure that captures
   it captures that one function value; the evidence of a reference is judged at the reference (rule
   11). Before, the capture was the frame's own function parameter, and a lambda that writes its
   parameter handed to it was refused as going where the checker does not follow it
   (`browser/inline/NestedFoldValue`).

   **A function held in a value** (*added 2026-11-27, #2657*; `Contract.held`, `Src.held`,
   `Frame.heldOf`, `callHeld`, `heldVal`, `answerOfHeld`). Every function that goes into a value met
   the `top` use where it went in (`mention`, rule 8): it asks nothing, and it keeps what it is
   handed. So a call of a function read at a location of a function type below a parameter or a
   capture (a list's elements, a field, a constructor's argument; `heldOf`, never a sender) is a call
   of unknown code in all but its answer: each argument and the function escape there (`callHeld`).
   Its answer is the answer root of that location's draft, and the contract names it `held(i, e)`:
   what the functions at parameter location `i` answer at their answer entry `e`. The draft's `Fn`
   (`Contract.held[i]`) says what the body hands them. A caller reads `held(i, e)` off each function
   its argument holds at location `i` (`heldVal`): a list literal's elements (`Root.elems`), a
   construction's parts, or the frame's own location below a parameter or a capture, whose answer is
   its own draft's in turn; each known function's answer is its contract's, handed what `held[i]`
   says. A list made with a spread, a base or a front, a list a callee answers, and any value the walk
   cannot name there give the lost answer (§3.2). Before, the answer of such a call was the answer of
   unknown code, `outside` and every cell in sight, and a list it answered was refused
   (`browser/inline/FunctionElements`). The draft holds what the frame's own calls hand the function
   (`callHeld`), and nothing else: where such a function reaches another use, a callback's parameter
   through a row (`List.foldl works Valid λwork acc → … work input`), its answer there is the draft's
   only when the use hands it no cell (`handsCells`), and else the lost answer of what the use hands
   it (`heldLost`). *Amended 2026-11-27 (#2657):* before, the draft's answer was read there too, with
   none of what the callback handed it, so a validator answering the list the callback captured was
   read as a new one (`run/HeldThroughCallbackLive`, `check/bad/inline/FunctionElementBorrowed`).
   *Amended 2026-12-29 (#3327): handed on as a value, and read through a version.* Three places read
   such a function as no function of the frame's, and its run inside a call was then no event of the
   frame's, so a caller that knows the function never judged what it kept of a cell there:
   - **A version** *Withdrawn 2026-12-30 (#3341), with §13 item 5: no frame follows a cell (§13 item 14, *What goes*).* A version of a tracked parameter or capture (§13 item 5) holds, at a location that is no
     cell's contents, what the root holds there, so a function read there is the root's own
     (`heldOf`, as `heldVal` reads it). A call's arguments and a closure's captures are read at
     the cells' latest versions (`cellsNow`, `capVal`): after a store into `b.cell`, `b.send`
     read there was a part of the version, and no held function.
   - **Handed on as a value**, to a callee's function parameter (`twice b.send`, `s = b.send; twice
     s`) or as a capture of a closure that a callee runs (`(b.send) ⊤` and `s = b.send; s ⊤` inside
     a closure capture `b.send`, not `b`), the function meets the use as at a callee's `held` use
     (`flowHeld`, from `judge`): what the use hands it goes into its draft, and its run within the
     call is a `run` of the frame's own (§13 item 11, (A), (C) 7). Before, it met the use as unknown
     code only, which notes nothing for a use that does not lose it. It is still unknown code as well
     (`flowUnknown`): a callee that writes what it handed it, or hands its answer back to a writer, is
     refused as before, since no caller judges the draft for a use that is not a callee's `held` one
     (`run/SanitiserNeedComparison`).
   - **A holder keeps it** (`keepsFn`: it can run it after the call) only where its contract answers
     the function's own location or lets it escape, or the parameter whole: a value that escapes or
     is answered whole has the flag at each of its locations, the function's among them. Before, a
     flag at any location of the parameter counted, so `helper b`, whose contract has `flag_a` at
     the contents of `b.cell`, kept `b.send`, and its caller played no `run` of its own function `k` there.
   So `helper b = twice λ⊤ → (Ref.set b.cell l; (b.send) ⊤; Ref.update b.cell push)`, called by a
   frame as `helper { cell = r, send = k }` with `k` the frame's own parameter, publishes the run of
   `b.send` with the stored list held and written after; the frame publishes it as the run of `k`,
   with a park after it; and the caller that hands `λ⊤ → keepFrom q r`, which offers that list to a
   queue, is refused. Before, it was accepted, and the push changed the list the queue kept (a
   `--sanitize-lists` build trapped). Every holder (`twice`, `List.map`, `List.foldl`) and every
   form of the call (`b.send ⊤`, `(b.send) ⊤`, `s = b.send; s ⊤`, `twice b.send`) is refused
   (`run/HeldSendAfterStoreLive`), and the twin whose `k` does nothing is accepted
   (`run/HeldSendAfterStore`). A `k` that offers a copy of the list is refused, as it is with no
   holder: the frame's function went into the record, which met the `top` use (`mention`), so the
   caller shares the cells it captured, and the park after the run is one of a cell it does not
   follow (§13 item 11, (C) 3).

   **Handed to a callee that runs it** (*added 2026-12-08, #2501 item 1*; `Frame.flowHeld`,
   `flowHeldIn`, `flowDraft`, `heldFlowed`, `HeldFlow`). A call whose callee's contract runs the
   functions held at one of its parameter locations (`Contract.held[i]`), where the argument holds
   there the frame's own held location (a part of a parameter or a capture, `heldOf`: `rest` of
   `[ check, …rest ]` handed back to the closure that `firstOf` answers), hands those functions
   what `held[i]` says, read through the call's arguments. The frame hands it them: it goes into
   the location's draft as at the frame's own call of them (`callHeld`), and it escapes there, since
   the functions met the `top` use where they went into the value and keep what they are handed
   (`escapeSupplies`). So the draft's `Fn`, which the frame's caller reads, holds what every run of
   them that the frame causes hands them, and their answer at that use is the answer root of the
   draft (`ownAnswerDi`), as at the frame's own call, not the lost answer. The caller reads that
   root as `held(i, e)` off the known functions its argument holds there, each handed what the
   draft says: what the frame's own calls hand them and what the callee hands them, an answer of
   theirs among it (`held(i, e)` in a supply, read as the same answer). The judgment of an answer
   the callee hands back to a writer is unchanged (`fnsAnswerOwn`, `Fn.ans_own`); a use the callee
   loses makes the draft lost (`flowDraft`) and still hands it what it hands (*What a lost draft is
   handed*, below); a use of another arity makes it lost and hands it nothing, and the answer there
   stays the lost one.
   Any other function at the use (one the frame made, a known one in a list literal) is read off
   its contract as before. Before, the answer at such a use was lost wherever the use handed the
   functions a cell (`handsCells`), so a generic validator list run by a recursion through the
   closure `firstOf` answers made every error list of `bench/corpus/FormValidation` `unknown`, and
   `andMap`'s `++` of them was refused (`run/HeldRunByCallee`; its live twin `HeldRunByCalleeLive`,
   whose validator answers the list it is handed, stays refused).
   **And where the callee lets their answer escape** (`Fn.ans_escapes` of `held[i]`: it sends it to
   a `Deferred` or a `Queue`, which keep it, or hands it to one of those functions, which keeps
   what it is handed), each answer of each function the argument holds there escapes at the call,
   at each entry of the answer that escaped (`Fn.ans_escapes_at`, `escapeAnswerAt`: a walked body
   names the entries its escapes reached; a row or a join of two readings, every entry), whatever
   the argument is: a list literal's functions by their contracts, the frame's own held location by
   its draft, anything else as the lost answer. So `firstOf`'s closure, which hands the next
   validator the value of `Valid v` and answers `invalid` as it is, lets `#Valid.0` escape and
   not `#Invalid.0`.
   *Before, no caller read that flag of a held use: a function held in a list whose answer the callee
   sent to a `Deferred` and answered gave the caller a fresh list, written in place while the
   `Deferred` held it (this rule's adversarial review; the direct call trapped before the rule, the
   call through `rest` after it; `run/HeldAnswerSentLive`, its dead twin `HeldAnswerSent`).*

   **What a lost draft is handed** (*added 2026-12-08, #2837*; `Frame.flowDraft`, `draftSupply`,
   `flowHeldIn`, `flowHeldDraft`, `draftFlowed`). A draft holds what every use the frame follows
   hands its function, lost or not: a use that loses the function, and a use of a draft that is lost
   already (the function went into a value, `mention`), hand it their supply all the same, as the
   frame's own call of a lost draft does (`callDraft`). Only a use of another arity hands it
   nothing, and the function's answer there is the lost one. The frame reads the function's answer
   at a use through its draft (`answerOf`, `answerOfParam`), and a caller reads that answer off the
   known function's contract, handed what the draft says: a draft that dropped what a use handed gave
   the caller an answer that held none of it. A slot of the draft at which the use's type has no
   location that can name a cell of it (the function, generalised, over `a`; the use over `Int`) is
   handed nothing, as `slotsOf` reads it (§3.4: what a cast put in a value of no location escaped
   where it was cast), where before it was the lost supply, and every cell in sight was in the
   function's answer.
   **A draft is made at one type** (*added 2026-12-19, #3030*; `Frame.draftOf`, `polyLocal`,
   `otherType`). A draft has one layout for each parameter and one for the answer, and each call of
   the function reads its arguments at the draft's places and gives its answer root the draft's
   answer place. A captured local that the type check generalised (`idL x = x`, `idL = λx → x`,
   `idL = pick _ 0`, annotated or not) can be named in the code's text at two instances of its type
   (`idL [ 0 ]` and `idL c` with `c : Ref (List Int)`), and two instances are no two readings of one
   type position: a cell's handle and contents read at a list's places have no location there, and
   a location placed nowhere holds nothing (§3.4). So where the code's text (its body and every code
   inside it) names the captured local at two function types whose parameters or answer are other
   readings (`sameReading`: two layouts of other entries, or, where a layout has a function's location,
   which is read through the function's own type too, two places; `List Int` and `List String` are
   one reading), its draft is made at the local's own type, of which each use's type is an
   instance, and each use reads its argument and its answer as at a contract written for a wider
   type (§3.4). A local that the text binds to another as it is (`g = idL`) is that other one: its uses are the
   other's. Otherwise the draft is made at the type of its first use, as before: every use is at
   that type, and a draft at the local's own type would read a call's answer at a type variable,
   which a reader at the use's type takes for a cast (`narrowed`). The scan is one walk of the
   text, a step for each instruction, each place and each step of a chain of such bindings (§8);
   past the budget every local is read as named at two types. A code inside reads its own text, so
   its draft can be at one instance where the code around it has the local's own type: the
   composition then reads a draft of an instance through one of a wider type, as it reads a code's
   contract. A use that still meets a draft of one instance at another reading (a call of it, or a
   callee it is handed to) is one that no reading of the draft is: in **every** build the
   function is lost there, a call of it answers no claim (`giveUp`), and the declaration gives up
   (§9). *Before, the draft was made at the type of the first call, and a call at another instance
   read its argument and its answer at the first one's places: a safe build stopped
   (`checkPlaced`, in `callDraft`, `pairedLeaves` and a callee's supply, `ownSupply`), and a
   release build dropped the locations, so `Ref.update (idL c) λv → List.push v 9` was not judged
   against a loan of `c`'s contents read before it, and printed `1,9` for `1`
   (`run/PolyLocalInClosureLive`, its twin `run/PolyLocalInClosure`,
   `browser/inline/PolyLocalInClosureLive`). The draft of the frame's own function parameter, and
   of a function held in a value, is at one type: a parameter is not generalised, and a held
   location's type is the root's own (`heldType`).*
   *Amended 2026-12-19 (#3034):* the backstop runs at every use, not only at a call. The draft of a
   field path a closure captures early (`eagerCapture`), which is typed at the path's first read and
   which the scan does not make at the local's own type, and the draft of the functions held below
   such a root, whose type is that instance too, are each made at one type (`FnDraft.one_type`,
   `eagerRoot`), so `otherType` reads a call of them too (`callParam`, `callHeld`). A root captured
   whole has the local's own type, which a generalised local (`p = ( λx → x, 1 )`) reads at each
   instance of it, as before. And every use that hands the draft something (`draftSupply`: a call, a callee the
   function is handed to, a callee that runs it out of a value, an inner use a code's contract
   composes) reads each entry at which it hands a cell at an entry of the draft (`draftCoversUse`): an
   entry the use's entry covers, a wide one at or above it, or one no entry of the use covers (read as
   every cell in sight, `supplyLost`). A wide entry of the use (a type variable of a callee's) is read
   at each entry of the draft below it, and where the draft has none its type holds no cell there. An
   entry no entry of the draft reads is a use at another reading: in every build the function is lost
   there and the declaration gives up (§9), and safe builds assert that the supply loop read each such
   entry. *Before, `otherType` ran only at a direct call and a direct hand-on of the frame's own
   function, and `draftSupply` walked only the draft's entries, so an entry the use had and the draft
   lacked was dropped in every build (code readers CR55 and CR56: an early field path read at two
   instances, `app { run = r.f } c`, a nested closure that handed a generalised `r.f` on; no program
   was found that it made wrong, since another rule refused first).*
   **A function held below a capture of a code handed on** (*added 2026-12-19, #3031*;
   `Frame.flowCaptures`). A known code that a callee runs (`List.map xs λj → … p.0 k …`, a closure
   that captured `p = ( g, 1 )`) runs the functions held below its captures as a direct call of it
   does: what the code hands them, the frame hands them, so each meets an inner use with the
   capture's held `Fn` (`flowHeldIn`, as `applyAt` flows them for a direct call), and what it hands
   them escapes there, as at unknown code. Where the code lets their answer escape (`Fn.ans_escapes`),
   so does each answer of the functions there, at a holder that knows the code; a lost code (`top`)
   hands them nothing of the frame's that did not escape with its captures (`captureEscapes`), and
   its answers are not read there (each answer of a held function read again walks the answers of
   every function it captured, once for each path to it: `bounded-walk-faults/record-dag`). Then the frame's draft of the functions held below its own
   capture holds what the code handed them, and its caller reads their answer off their contracts
   handed that. *Before, only their answers were judged there (`Fn.ans_own`, `fnsAnswerOwn`), and
   `captureCells` flows only a capture that is itself a function: the draft was handed nothing, the
   caller read `p.0`'s answer (`λx → x` answers its parameter) as holding none of `k`, and
   `List.push (p.0 k) 9` wrote in place the list `k` read after (`run/HeldCaptureRunByCalleeLive`,
   its twin `run/HeldCaptureRunByCallee`). A function captured whole met that inner use already.*
   *Amended 2026-12-20 (#3033):* where a call runs the code within it and plays the code's moments
   (`captureCells`, §13 item 11, (C) 4), the functions held below each capture meet that inner use at
   the `run` moment of their held location, inside the plays, as `applyAt` flows them for a direct
   call; `flowCaptures` flows them only where no play was made. Before, they were flowed after the
   plays, at the state of the cells after the code's last moment, and only their escape (what is
   handed to a held function escapes) covered a write that a moment before it could see.
   **The frame's own function in a value.** The frame's own function parameter or capture that a
   value holds where a callee runs it (`useRec { run = cb } x a`, `runMay (Just cb) x a`, a tuple, a
   list literal) meets that `held` use as the functions held below a parameter do (`flowHeldIn`): it
   met the `top` use where it went into the value, so what the use hands it escapes there, and it
   goes into its draft, whose answer is its answer at the use; a callee that hands that answer back
   to a writer asks the caller to judge it (`Fn.ans_own`), as at a direct use (`flowOwn`), since the
   function is the frame's own and its caller knows it. Where no flow recorded the use, its answer at
   the use is the lost one (`heldLost`), as a held location's is.
   *Before, `g = λx a → useRec { run = cb } x a` with `cb = λx a → a` answered a fresh cell: the
   capture's draft was lost where the record was made, no rule handed it what `useRec` hands it, and
   the caller's `List.push` of the answer wrote in place the list it handed `g`, read after
   (`run/HeldRootInRecordLive`, `browser/inline/HeldRootInRuleLive`, the `function-values` sweep's
   `recarg` family; their dead twins `HeldRootInRecord`, `HeldRootInRule`, whose functions answer
   new lists). So did a function parameter kept in a value and called, read through a closure (`g =
   λx a → useG cb x a` with `useG cb x a = (k = Just cb; cb x a)`): `g`'s draft of `cb` was lost at
   `useG`'s lost use and held none of what `useG` hands it (`HeldRootInRecordLive`'s `keptCall`). The dead twins of the `recarg` family, accepted before, are
   refused now: `useRec` lets the list it hands the function in the record escape (a function in a
   value keeps what it is handed), and only the empty answer hid it.*

   **A function the holder knows** (*added 2026-12-10, #2864*; `Contract.Fn.hands`,
   `Frame.noteHandsVal`, `draftHands`, `handedAnswer`, `madeCode`). A holder that hands the function
   it runs, at one of that function's own function parameters, a function it knows itself (a
   top-level `same`, its own `λx → x`, a generic `identity`) hands a value that no source of its
   `Fn`'s supply names: the supply names the cells a function holds, not what it answers. So the
   holder's contract names those functions, per parameter of the function (`Fn.hands`), as
   `Contract.answers` names a function a body answers: each known code with the parameter or capture
   of the holder that each capture is (`Made`). A frame's draft takes them at each of its own calls
   of the function (`callDraft`) and from each use that hands the function on (`draftSupply`): the
   use's own `hands`, made over the use's arguments, and the known codes a parameter source of the
   slot is in the frame. Where one is no such code (a closure over a local), or a holder has no
   fact (a row, words), the parameter's entry is null. A caller that reads the answer of that
   function parameter off the known function at the use (`answerSrcs`, `handedAnswer`) reads each
   code's answer off its contract, handed what the known function hands it there; where the entry
   is null, or the contract has no fact and the slot no source, the function there is the default,
   whose answer is the lost one. And where the holder of the known function writes a cell after it
   handed it on (`rewritesOf`), its function parameters meet the default as before (`defaultParams`):
   what the function keeps of what a named code answers is no question that code's contract
   answers. A cell the known function made, handed the function there and stored in a cell it was
   handed escapes at the call where the caller reads it through that answer (`escapeStoredFresh`):
   the holder's contract names that store only as `outside`, and the caller has the cell here as
   it has one in the known function's own answer (`storedInParam`, §13 item 9). No source at a
   function's location is not no function. *Blind round FC: `runP f l = f same l` with `withArg g l
   = g l` read `runP withArg s` as holding no cell, and `List.push (runP withArg s) 7` wrote `s` in
   place while it was read after; so did the list a function let escape to a `Queue` before it
   answered what `g` answers of it (#2841's shape through such a holder; `run/HolderKnownFnLive`,
   its dead twin `HolderKnownFn`). Its adversarial review: a callback that kept what the known code
   answered while the holder wrote the list after, and a function that stored in a cell the list it
   handed the known code (`HolderKnownFnLive`'s `holdKeep`, `holdKeepLost` and `storeIt`).*

   **What the known function says of that answer** (*added 2026-12-10, #2881*;
   `Frame.answerHeldElsewhere`, `answerSrcs`). Where the caller reads the answer of a function that the
   known function `code` is handed or captured, at a use (`answerSrcs` with an `answer` source, through
   `handedAnswer` or the capture), the cells it reads take every fact `code`'s contract states of that
   function's answer (`Fn` of the parameter), by the cell and not by the entry (below, *One cell,
   wherever that answer holds it*): where `code` lets it escape at an entry that is the one read,
   above it or below it (`Fn.ans_escapes`, `ans_escapes_at`: a `Queue`, a `Deferred`, a fiber that
   captured it, a top-level value, a value that escapes, unknown code), stores it in a cell it is handed
   or one the frame shared (`storedInParam`), or hands it to a function judged at another use than the caller's (`handsSrcOn`: a holder runs `code`, or a callee runs it out of a value, a `held` use, where `code` met the `top` use as it went into the value and its function parameters were handed the default there, under names no reader at the `held` use reads),
   each cell read there escapes at the call; a cell `code` made, handed that function and stored comes
   back through the answer and escapes too (`escapeStoredFresh`); where it writes the answer or hands it
   to a writer (`Fn.ans_own`), `code` is refused at every holder but a direct call (`asksOwnAnswers`,
   `ownSupply`). One rule for all of them: what `code`'s contract says holds that answer elsewhere holds
   each cell the caller reads of it, whatever function the answer is read off — one the holder knows
   (`Fn.hands`), one the caller handed beside `code` (a source of the slot), the frame's own (its draft),
   or the lost one. Where a judgment at a use inside `code` reads that answer (a source `answer` of
   `code`'s own parameter at an inner use: what `code` hands its other function parameter, judged
   where the holder hands that one a function that keeps it; `answerOfParam`), it reads it as the
   caller does (`handedAnswer`), not as the lost answer, which holds no cell a known function makes:
   one cell has one name wherever it is read (§4.2). The escape of what the holder hands there (*A function parameter whose answer the
   function lets escape*, below) escapes the cells a function holds, not one it makes when it runs: such
   a cell is new at each run, and has its name only where the caller reads it through the answer, so the
   fact is applied there. The fact is of the answer, not of one run: a callback that lets one run's answer
   escape and answers another run's is refused, the pessimistic side. *Blind round FG: `runR f = f mk ⊤` with `mk _ = [ 5, 5 ]`, and `List.push
   (runR λk u → (l = k u; _ = Queue.offer qu l; l)) 7` wrote in place the list the queue held; so did a
   `Deferred`, a spawned fiber that captured the list, a top-level `Deferred` on a page, and the known
   function handed beside the callback (`apply2 f k = f k ⊤`, a record `kit.run kit.make ⊤`): only a
   store into a cell was applied. Its class audit: a callback that handed the list to its other
   function parameter, to which the holder handed `keepTop`, a function that keeps it in a top-level
   `Queue` (`runK f = f mk keepTop ⊤`, and `keepTop` handed beside): the judgment of `keepTop` read
   the answer of `k` as the lost one; and the same callback in a record (`kit.run mk keepTop ⊤`), a `Maybe` or a tuple, which was judged only at `top` (the review's `h1kitkeep` to `h8maybestore`; `run/KnownFnAnswerEscapesLive`'s `w16`, `w17`; `run/KnownFnAnswerEscapesLive`, its dead twin `KnownFnAnswerEscapes`,
   `browser/inline/RecordKnownFnAnswerEscapesLive`).*

   **One cell, wherever that answer holds it** (*amended 2026-12-11, #2892*; `Frame.heldEntries`,
   `escapeHeldEntries`). The facts above name an entry of the function's answer by its layout, the one
   `code`'s contract knows; the cells are the function's. The function there can answer one cell at two
   entries that are neither above nor below each other: `mk2 _ = (l = [ 5, 5 ]; ( l, l ))`, a record
   `{ a = l, b = l }`, `( Just l, l )`, a `Ref` of `l` beside `l`. Its own contract is `nonlinear`;
   `code`'s walk read that answer as an opaque root whose entries are apart. So a comparison of the
   entry `code` let escape, stored or handed on with the entry the caller reads says nothing of the
   cells, and the fact is not applied by it: one cell has one name wherever it is read (§4.2), and a
   fact about a cell holds at every entry that holds the cell. Where the caller reads an entry of that
   answer that meets none of them, each entry the contract holds elsewhere (`heldEntries`: the escaped
   ones, those a renewal stores, those handed to a function judged at another use) is read off the same
   function as the entry read, through the same resolver (`handedAnswer`, or the capture), and so under
   the same names, and each cell read there escapes at the call: where the function answered one cell at
   both entries, the cell the caller reads is the one that escaped. That read takes the most names (no
   `held_level`, no `typed` claim). A cell read there that the caller does not read escaped all the
   same, which it did. The hand-on to `code`'s other function parameter was applied by the cell already
   (`answerOfParam`'s inner branch, above). *Code reader CR29: `runT f = f mk2 ⊤` and `cbT k u = (( x, y
   ) = k u; _ = Queue.offer gq x; y)`: the callback's contract said entry `.0` escaped, the caller read
   `.1`, no prefix related them, and `List.push (runT cbT) 7` wrote in place the list the queue held; so
   did a `Deferred`, a lambda, `mk2` handed beside the callback, the record form, a `Ref.set` of `x` into
   a captured `Ref` (the store, older than #2881), and a record of two `Note`s on `browser-inline`
   (`run/KnownFnAnswerOtherEntryLive`, its dead twin `KnownFnAnswerOtherEntry`,
   `browser/inline/RecordKnownFnAnswerOtherEntryLive` and its dead twin).*

   **What the holder hands back** (`Fn.ans_own`, `handedAnswersOwn`, `fnsAnswerOwn`). Where a known
   function at a use writes what the holder hands it, and that is an answer of a function the holder
   hands the known function at a parameter of its own, or of one it captured (a fold's callback that
   answers `work ⊤`), the answer must be `own` (rule 8): the known function passes it on once
   (`passesOn`), and each function that can be there answers its own. A known one is judged there
   (`answerOwn`). The frame's own function parameter, and the functions held below a parameter or a
   capture, are their caller's to judge: their draft is `ans_own`, a direct call judges each function
   its argument holds there (`applyAt`, `flowCode`, `flowCaptures`), and a holder that does not know
   them refuses (`asksOwnAnswers`, `flowUnknown`, `flowCode` at a lost use). Before, only a captured
   function that the walk knew could answer `own` there.

   **A function a body answers** (`Contract.answers`, `Frame.answersOf`, `madeVal`, `neverVal`).
   Where a body's result is of a function type and each function it answers is a known code of its
   module whose every capture is a whole parameter or capture of the body (or a version of one, whose
   cells' contents a store renewed: §13 item 8, amended 2026-12-08), or holds no cell, the
   contract names those codes, each with its contract and the parameter each capture is. A caller
   makes the closure the call answers out of them, over its own arguments, as if it made it there: it
   is one more holder of those arguments, whose escapes the contract lists, since the answer met `top`
   in the callee. Where no fact says, the answer is a function the caller does not know, as before. A
   group's rounds start from no code answered, and the codes of two rounds join code by code; a call
   of what a callee that answers no code answers runs no code and answers nothing (`neverVal`): no run
   of that callee answers a function, so no run reaches the call. Before, the closure a function
   answered was unknown code to its caller (`browser/inline/ReturnedValidator`).

   **A function that comes back out of its holder** (*added 2026-12-20, #3047, #3048*;
   `Contract.whole`, `Frame.identityCall`, `answersWhole`, `madeCaptured`, `madeOk`, `heldOutTop`,
   `flowCaptures`, `fnLike`). A function the walk knows is a value, not a set of cells: the location of
   a function type (`closure`) names what it captured. So a source that names a parameter at an answer
   of a function type says that the answer holds the parameter's cells, as `hold x = λ⊤ → x` holds
   `x`; it does not say that the answer is the parameter. A function the walk knows leaves the known
   state only through `flow` (§2). So wherever a holder can give it back as cells, it meets the `top`
   use first, and where the holder gives it back whole, the caller reads the answer as that function,
   with its contract. Four readings keep this, for every holder: a closure's capture at any depth, a
   closure's answer, a type variable of a generic.
   - *An identity at an answer of a function type is a fact of the body.* A call answers its argument
     as it is (`identityCall`) at an answer of a function type only where every answer of the walked body
     is the parameter itself (`Contract.exact`), or where the build writes the call as its argument
     (`Js.from`, `Js.to`).
   - *An answer that is a parameter itself* (`Contract.whole`, `answersWhole`). The contract names the
     parameter, a capture of a code included, that every answer of the walked body is, whole, through
     identities only (`exact` is the same fact of parameter 0 alone). A caller that reads the answer of
     such a call as one function, at a call that does not cast, reads it as the argument there, the
     function it is, where the body does nothing else with that parameter (`namedElsewhere`: no flag
     but a read and an answer, no function held below it, no renewal of it or that names it, no supply
     that names it, no moment at it, no code of `answers_at` that captures it, no arms).
   - *An argument kept for the closure the call answers* (`madeCaptured`). An argument at a parameter
     of no function type that only goes into the closures that the contract answers
     (`Contract.answers`, and nowhere else by `namedElsewhere`) is held there as it is: the caller
     makes the closure over its own argument (`madeVal`). So `call` does not send it to the `top` use
     (`mention`), and `applyAt` does where the call makes no such closure (`madeOk`: another reading
     of the answer, a cast, a code it cannot make).
   - *A function at a location of no function type meets `top` where it can come out as cells*
     (`heldOutTop`, `flowCaptures`). A closure made so holds the function at a capture whose location
     is a type variable: its code cannot run it, only keep it or answer it. At a direct call of the
     code, it meets `top` before the call's escapes and writes unless the call answers it whole (above);
     at every other use of the closure (`flowCode`: a holder that runs it, a callee that loses it, the
     default) it meets `top`, since that holder reads the code's answer as cells.
   So `x0 = (hold (λq → List.push q 191)) ⊤` is the writer itself, and `z = x0 y` writes `y` in place
   only where `y` is not read after; `runK (hold w)`, a closure that answers `( w, 0 )`, `{ h = w }`,
   `[ w ]`, `Just w` or a closure inside a closure, a partial application, a fiber's answer: each sends `w`
   to `top`, where a writer of its parameter is refused. *Before, `hold`'s contract (the parameter at
   the closure's location) was read as an identity's: `(hold w) ⊤` was the call `w ⊤`, `x0` the list
   it answered, and `x0 y` a call of unknown code, so the writer's write of its parameter was judged
   at no holder, and the in-place build printed `1,2,191` for `1,2`; so did `Ref.update c k`, `Ref.modify`
   and a writer fiber across a park with `k` such a writer while a loan of `c` lived, and a local `mk g
   = λ⊤ → g` (blind round JU; `run/HoldWriterLive`, `run/HoldWriterCellLive`, their dead twins
   `run/HoldWriter`, `run/HoldWriterCell`). The same misreading made `runK (hold ( k, [ 1 ] ))` a call of
   the tuple: the safe build stopped in `checkSharedRun` (§9; `run/HoldTupleRunK`), and the release
   build judged a value of another type.*

   **No function reaches a value unmet** (*added 2026-12-21, #3052*; `Frame.mention`, `Node.met`,
   `caseOf`, `checkMet`). The readings above rest on one invariant: **a function the walk knows that a
   value holds met a use before the value reaches a value position** (an item of a construction, an
   argument at a parameter of no function type, a result, a local read as a value, a cell's contents).
   A value reaches a value position at one place, `mention`, which sends a function to `top`, and a
   value that holds others is trusted there only by a positive fact that its functions met it:
   - *a construction* (a record, a tuple, a list literal, a constructor's application) reads each part
     as a value, so each part met `top` where the construction was made;
   - *a join* met it only where a rule says so (`Node.met`): the join of a `case` read as a value (or
     bound, whose arms are values), each of whose arms was read as a value in its arm. Every other join
     is one whose arms met no use there: a `case` read at a function parameter, as a callee or as an
     identity's argument (`.fn_arg`, which `caseOf` passes on to its arms), the closures a call makes
     for a contract that answers two lambdas (`madeOf`), the arms of a callee's contract (`applyArms`),
     a join rebuilt by a projection, and the contents of a cell joined after a `case`. Such a join
     meets `top` at `mention`, each of its arms that can be a function (`fnLike`), whatever its place: a
     cast puts a function at a constructor's or a record's place (a walked body that answers its
     parameter as it is, `Js.to (Js.from w)`). `fnLike` keeps its answer on the join (`Node.fn_like`), so
     a DAG of joins is read once for each join, not once for each path to it (§8). A join that a reading rebuilds with the same functions in its arms
     (`cellsNow`) keeps the fact;
   - *a value of no claim* holds what the rule that made it judged: unknown code's arguments, read as
     values; an entry's fields (§6.14) and markup's handlers (§6.12), each at its own rule; an
     identity's argument read at another type (`punned`), which meets `top` there. It holds no other
     function, and no rule reads one out of it as a known function.
   An argument read at a function parameter met that parameter's use (`flow`); one kept for the closure
   a call answers (`madeCaptured`) is the closure's capture, which meets `top` with the closure
   (`heldOutTop`); one that an identity or a contract's `whole` answers as it is reaches the value
   position that reads the call, where `mention` applies. So the own-parameter case of `heldOutTop`,
   which sends nothing to `top` because `mention` did, holds for every argument but an identity's.
   Safe builds check the invariant at each value position and at that case of `heldOutTop`: each
   closure and each of the frame's own function parameters that the value holds (the arms of a join,
   the parts of a construction, to a depth of 6) met `top` (`Node.topped`, set by `flow`; §9). *Before,
   `mention` returned at once for any join, so `[ myId (if c then w1 else w2) ]` (older than #3047),
   `[ sel 1 w ]` with `sel n x = if n > 0 then λ⊤ → x else λ⊤ → x`, `{ k = sel 1 w }`, `Ref.make [ sel
   1 w ]`, `[ (hold (if c then w1 else w2)) ⊤ ]` (both new with #3047), a frame's own function
   parameter held so, and the same on `browser-inline` (`Cmd.task`) put a writer of its parameter in a
   value that met no use; it was read back out and run on a list read after, which the in-place build
   wrote (`1,2,191` for `1,2`; code reader CR59; `run/JoinWriterHeldLive`, its dead twin
   `run/JoinWriterHeld`, `browser/inline/JoinWriterHeldLive` and its dead twin).*

   **A function held in a value a callee answers** (*added 2026-12-08, #2840*; `Contract.answers_at`,
   `Frame.answersBelow`, `Root.made`, `madeAt`, `madeHere`). The same fact is kept for each entry of
   the result below the whole result that is of a function type and names one value: a constructor's
   argument, a field, a tuple's item, with no element step and no deep level on the way
   (`Loc.Entry.single`). Where each function the body's result can hold there (`project` of the
   result, each arm of a join, `fnMembers`) is a known code whose every capture is a whole parameter
   or capture of the body, or holds no cell, the contract names those codes at that entry
   (`answers_at`); a lambda that a callee of another module answered is named with its module
   (`Contract.Made.decl`). A caller makes, at the call, the closure each is over its own arguments
   (`madeVal`) and keeps it with the root of the call's answer, at that entry (`Root.made`). The
   answer's atoms do not change: the cells of the captures are at the entry as the contract's sources
   say. The closure is read only where a rule asks which function a value holds at a location of a
   function type: a function held in a value that a callee runs (`heldVal`, `held(i, e)`, above), and
   the contract of the caller's own answer. So `Http.request` handed an `Expect` that the program made
   with `Http.expectSchema s` runs the function that `expectSchema` put in it, and its answer is that
   function's answer over `s` (rule 14, *A decoding run of a parameter's schema*). Everywhere else a
   function read out of a callee's answer is one the caller does not know, as before. *Invariant: the
   closures at an entry are every function that a run of the callee can leave there*, since the
   contract names the codes only where every value of the result's join at that entry is one of them.

   A function held below a parameter at a constructor's argument whose type is not one of the type's
   parameters (`Expect String (Response String → Result x a)`) is typed off the declaring module's
   BIR: the argument's term is read with the type's parameters bound to the location's arguments, a
   function, an application of a nominal type, a tuple or the unit, and any other term has no type, as
   before (`Mod.typeAtRead`, `termVar`); at a call of the function, its type is the callee's
   (`heldOfAt`). Before, such a location had no type, so no draft, and a call of the function there
   was a call of unknown code. Before both, the function in a value a callee answered gave the lost
   answer, so the todo example's page, whose commands send `Http.request` with an `expect` made by
   `Http.expectSchema`, decoded into `outside`, and its push onto the decoded list was refused at the
   entry (`browser/inline/HttpDecodedPush`, `run/HeldInAnswer`; their live twins
   `HttpDecodedPushLive`, `HeldInAnswerLive`).
   Typing such a location moves a write of what the function answers from the body to its caller
   (`Fn.ans_own`, *What the holder hands back*), so a contract that asks it (`Contract.asksOwn`) is
   read as one that writes what it is handed by code that follows none of those functions: a
   derived comparison and evidence (rule 11, `Mod.edgeEffect`) and a partial application. *The
   adversarial review of #2840: `( q, 1 ) == ( q, 1 )` ran a `Box.eq` that pushes onto what the
   function in `q` answers, a list read after, and the push was accepted
   (`run/HeldAnswerComparedLive`; its dead twin `HeldAnswerCompared` calls `eq` itself).*

   *The work it adds (kernel §8).* A typed location makes a draft where there was none, and a call
   through a chain of such holders (`Http.send`, `commanded`, `request`, `transfer`) asks, at each,
   what the callee hands the functions there. Two readings keep that in budget and change no verdict:
   the lost answer of the functions at one use is read once for every entry of the answer that asks
   it (`heldLost`, `held_lost`), and a write of a cell a callee made and let escape is tested first
   against the escape noted where its root was made (`Root.esc_at`), and the escapes after it latest
   first. Before, `Http.send` passed what it earns and the module published no contract.

   **A field called as a method** (`Frame.fieldCall`, `Fn.receiver`, `Contract.fn_known`,
   `knownFns`). `r.f a` compiles to `r.f(a)`, which JavaScript runs with `r` as `this`; a host's
   function there (a `Js.to` of a host function, a declaration whose body is JavaScript, what
   `Js.method` makes) can read `r` and keep it, and beni code reads no `this`. So where each function
   `r.f` can be is beni code (a closure, a constructor, a declaration whose body is beni), the call is
   a call of that function, and `r` is no operand of it. Where `r` is a parameter or a capture and
   `r.f` a location below it, the location's draft is `receiver`: a caller lets its argument escape
   unless each function the argument holds there is beni code, and a holder that does not know them
   lets what it hands there escape (`flowCode`, `flowCaptures`). Anywhere else `r` escapes, as at
   unknown code. At an entry (rule 13) the model's functions are those its producers answer: each
   producer's contract says, per answer entry of a function type, whether every function there is
   beni code or the function at a parameter location passed on (`fn_known`), and its `param` sources
   there must name the model alone. Where that fails at a location of a function type of the model,
   and a function of the record calls a function of the model as a method of it, no location of the
   model is `own`; a message with such a call (`msgOwn`) is never `update`'s own. The lowering is not
   changed. Before, the model escaped at every such call (`browser/inline/ModelCallback`).
   *Amended 2026-12-29 (#3322): nor is `r` an operand of the call's switch point.* Where each function
   `r.f` can be is beni code, or `r.f` is a location below a parameter or a capture called as a method
   of that root, the operands of the call's switch point (§13 item 12, *A switch point*: the probe,
   and the runs of the writers there and after the call, item 12 (c)) are the function `r.f` and the
   arguments, as at the call `(r.f) a`, and not the record: the walk reads the field where the call
   starts (`Frame.fieldFn`). So a body that stored a value in a cell of its parameter or capture and
   then calls a function held below it as a method makes, at that call, the `run k` of the held
   location (§13 item 11, amended 2026-12-16, (A)), whose moment holds what the body stored there:
   the caller, which knows the function, judges its run against that state (item 11, (C) 4), and one
   that does not know it plays the run as its own for its caller ((C) 7). The body cannot see that
   function, and only the caller can tell whether it keeps what the cell holds. A caller that lets
   its argument escape because a function there can be a host's (`receiver`, above) lets it escape
   before it plays the call's moments (`applyAt`, and where a holder plays a code's moments for the
   capture, `captureCells`): a host's function reads `this` at the call's own park, so each cell the
   argument holds is one the caller does not follow there, whose state escapes, and whose write after
   it refuses the call ((C) 3). *(Withdrawn 2026-12-30, #3341, with §13 items 5, 11 and 12: the rest of
   this paragraph.)* And a version of a tracked parameter or capture (§13 item 5) holds,
   at each location that is no cell's contents, what the root holds there, so a function held there
   is the root's own (`heldVal`). Before, the record was an operand of the switch point, which reads
   every cell it holds, so what the body stored in `m.world` escaped at `m.send n`: a frame callback
   that stored a new world and then called `m.send` was refused where the next frame wrote the world
   in place, though `s = m.send; s n` was accepted; and the holder that played the callback's runs
   read its capture `m` at the version the runs made, found no function of its own at `m.send`, and
   let all of `m` escape for the host's sake, so `simulate` let the world's contents escape and its
   caller refused the write (the Ball machine of #3290, `record_still_used simulate`;
   `browser/inline/CellFrameSendHeld`). Its live twin, whose `send` captured the cell and keeps the
   stored list of balls in a queue, stays refused: the function met the `top` use where it went into
   the record (`mention`), which shared the handle it captured, and the call's park on a handle the
   caller does not follow lets the stored world escape there and refuses the push of the next frame
   (`browser/inline/CellFrameSendHeldLive`).
3. **Capture** (`capture`, `codeValue`, `solveCodes`): a lambda or a local function is walked in its own
   frame, its captures are parameters of its contract, and the closure value holds them (`closureOf`). A
   capture bound after the closure is made is a `later` slot read as the value bound there (`capVal`;
   lowering guarantees it is bound before any run). Local functions that name each other in a cycle are
   one group walked to a fixed point (`findGroups`). *Invariant: a closure's leaves are its captures' at the
   locations a run of it reaches (below), or all of them where it is held whole.*

   **A kept closure is observed only through its calls** (`escape`, `heldLeaves`). A holder that the walk
   does not follow and that keeps a closure (an item of markup the runtime keeps, unknown code, a holder
   that lost the function) can do one thing with what the closure captured: run its code, at any time, any
   number of times. JavaScript gives no other way into a closure's environment, and an identity compare of
   the function reads none of it. A run of the code reaches a location of a capture only where its
   contract says so: a flag (read, written, escaped, handed to a function that can write), a source of its
   answer, or a supply to a function. So the cells a kept closure holds are the leaves of its captures at
   those locations, and only they escape; a capture location with no flag, no source and no supply is one
   that no run of the code reaches. A captured function (what its own calls reach is another contract's),
   a contract that casts (§3.4: its reads are not where the types say), and a draft (a contract of a round
   of a group, which can still grow) escape whole. *Research report 153: a handler `λ_ → Toggle todo.id`
   kept by the markup runtime escaped every slot of `todo`, and `update`'s in-place write of
   `todo.completed` was refused (TodoMVC); the handler reads `.id=` alone.*

   **Every holder of a closure observes it only through its runs** (*amended 2026-11-24, #2652*). The
   same reading holds wherever the walk reads the cells a closure holds, not only where a holder keeps
   it: a closure's leaves (`leaves`, so `allLeaves` and a result's sources; `reach`, the test of another
   operand, still reads each capture whole, the pessimistic side)
   are its captures' leaves at the locations its contract reaches (`closureReached`: a flag, a source
   of its answer, a supply, or a renewal of a cell it was handed, `capHeld`), and every cell
   of them where it is held whole (a captured function, a contract that casts, a draft). A writer's
   handle among the captures is kept: two holders of a handle are a fact of the handle (§13), not of
   an escape. A run is the one way into the environment, wherever the closure is: in a command, a
   subscription, a record, a tuple, a callee's answer. *Before, a closure inside a value held every
   cell of each capture, so `Cmd.task (λ⊤ → Navigation.goBack model.key 0) …` in `update`'s answer
   held every location of the model, none was `update`'s own (rule 13), and every write of `update`
   was refused (`browser/tea/NavigatePush`; `run/ClosureFieldInPlace` and its live twin).*

   **A later read of a closure is a read through its runs** (*added 2026-12-11, #2948*;
   `Frame.useReaches`, `reach_later`). The later-read test (§5 test 4) reads a closure so too: a
   holder that reads a closure after a write (a callee that runs it, `Log.withSink`'s sink, a
   function that keeps it) observes the write only where a run of it reaches the written cells, so
   the read reaches the closure's leaves above, not each capture whole. A run's own reads are
   reads of the run (rule 2, rule 8); this is the read of the closure value. Only the test of
   another operand (§5 test 2) still reads each capture whole. *Before, `keep model.kept _`
   handed to `Log.withSink` after `next = { model | n = … }` read `model` whole, though the run
   reads the slot `kept=` alone, and the update of `n` was refused (`later-use`;
   `browser/inline/LogCommandContext`, `run/ClosureReadsOtherField` and its live twin, a closure
   that reads the written field).*

   **A field path a closure captures** (*added 2026-11-27, #2657*; `Frame.eagerLocal`,
   `eagerCapture`, `eagerSlot`, `eagerRead`). A read in a code of a chain of field reads `l.f₁.….fₖ`
   (k ≥ 1, field reads alone) whose local `l` is a capture of the code, and which the code's text
   (its body and every code inside it) names nowhere but at the root of such chains
   (`Frame.readsWhole`: a local captured whole holds the record's slots through that capture, and an
   early read would only add a second holder of the same cells), and whose value holds no cell's
   handle (`Ref`, §13: a handle is followed by its versions where the code runs), is **read where the closure
   is made**, and the closure captures the value read there, not the record: the lowering binds the
   chain to a temporary at that point and the code reads the temporary (`ownership-checker.md`
   §31.6, v1's rule, which the lowering already applies to v1's rows: `backend.md` §4, *Hoists*). A
   field read is pure and cannot fail (`language.md` §11.11), so reading it earlier changes no value
   and no effect; and in the copying program the closure captured the old record, whose fields never
   change, so a value read before any write of the record is the value the copying program reads.
   The place is the one §31.6 names:
   - a lambda's chain is read where the lambda is made; one that an item of a `let` binds, where the
     walk reaches that item (made earlier because another code named it, its read waits);
   - a local function's chain is read where its `let` starts, since its closure exists from there
     (`language.md` §7, a hoisted `function`), and stamped with that time and context however late
     the walk makes it;
   - a chain of a local that the frame binds later (a lambda or a local function that names a later
     item, `let_forward_reference`) is read just after the item that binds it (`eagerAfterItem`);
   - a chain of a local of a frame around the one that makes the closure is a capture of that
     closure in its turn, carried out to the closure made in the local's own frame and read there
     once, for every closure inside it (#2617).

   In the frame that makes the closure, the read is a read of each slot of the chain at that time
   (§11 item 4, `readSlots`): a write before it in the same run meets it as a later read (§5, test
   4), and the lowering's read-first rule may place it before the write (§11 item 10). The closure
   then holds the chain's value at the locations its contract reaches, as for any capture: a list in
   the field is still held, and a write of that list is still judged against it; the record's slots
   are not held, so a write of the field after the closure is made, in this run or a later one, is no
   write of what the closure reads. A chain whose read is no part of the closure's own text (a
   member of the closure's group named in it, `memberValue`) is read there too, but its row is the
   other code's: `lex` marks the reads whose rows the frame writes, and only they are read first.

   It holds in an application's module (`Check.Mod.eager_ok`), whose records the lowering writes in
   place; in a module of core or a platform, and in a declaration with markup (whose lowering can
   make a closure where it renders, and evaluate a handler at the event, rule 12), every chain is
   read where the code runs, as before (`Frame.no_eager`). The rows go to the lowering of every
   module of the application, whether or not it writes (`Check.Result.eager`, `Enforce`): the record
   that one module's closure captured can be written in place by another's `update`. Before, a
   tagger `Pulsed model.label _` that `subscriptions` answers held the slot `model.label=`, so the
   entry found the label kept by a consumer and `update`'s write of it was refused
   (`browser/inline/LatestTagger`, `SubscriptionArgument`); and a command's body that reads
   `model.count` held the slot past the arm that wrote it (`BatchMapOldValue`,
   `ClosureNamesLocalAfterSuspension`, `RecordReadLambdaBoundAfter`, `RecordReadLocalFunction`,
   `RecordReadNestedClosure`). In place under the checker's oracle, the old tagger that `Inline.passOn` can
   apply after an `update` holds the old label, as the copying program's does.

   **A lambda that forwards to the frame's own function** (*added 2027-01-01, #3117*;
   `Frame.forwarded`). A lambda `λx₁ … xₙ → g x₁ … xₙ` (n ≥ 1) whose body is one call of a local `g`
   that is no parameter of the lambda, handed each parameter once and in order, each a variable
   pattern, with no evidence at the call or at the reference (§6.11), where `g` is, in the frame that
   makes the lambda, that frame's own function parameter or capture, bound by then, is read as `g`
   itself: the value is `g`'s. The lambda is walked all the same, since other rules read the
   contract of every lambda of the module (`Check.Mod.keptScan`); the closure that walk makes is
   read nowhere. Every run of the closure is one run of
   `g` with the same arguments, and it answers what that run answers; it captures `g` and nothing
   else. So every holder of the closure observes exactly what it would observe of `g`: what it hands,
   keeps, writes and reads, through `g`'s contract where a caller knows `g`, and as the default where
   it does not. The closure's JavaScript still exists; only the reading changes. The one observation
   that differs is `this` at a field called as a method (rule 2, *A field called as a method*): the
   lambda drops it, and `g` is read as a function that can be a host's, the pessimistic side. A
   callee that is no own function of the frame (a declaration, a local function, a function held in a
   value) is read as the lambda, as before. *Before, a wrapper `withLogging f = λmsg model → f msg
   model` answered a closure whose walk handed `f` its own parameters, which the wrapper's frame does
   not know, so its contract handed `f` `outside`; `withLogging update` was refused where `update`
   wrote its model, and the entry refused the record whose `update` it was
   (`writes/B3WrappedUpdate`, `browser/tea/OpaqueUpdate`, `OpaquePageKeys`; `run/ForwardingWrapper`;
   its live twin, whose lambdas hand a parameter twice or out of order and are read as
   lambdas, `run/ForwardingWrapperLive`).*
4. **Construct** (`built`, `listOf`, `spreadChain`, `appendChain`): a tuple, record or constructor names
   each part that holds a cell; a list literal's storage is the frame's own cell, its elements are the
   items' leaves as one run with `partDup`; a spread's base is written (a demand) and its storage is a new
   name; a prepend may answer its base's array unless the item is a new object (`newItem`). A list whose
   place has no element step — a literal typed by a callee's type variable, as `Js.call`'s argument list
   and `Js.object`'s fields are — has no location for its elements, so it is `unknown` over every value
   it was made of (§3.2); before, its elements went nowhere, and a list handed to JavaScript inside one
   did not escape (report 117 §10; research report 120 §5 found the same hole through `Hosted.tap`, where
   a subscription's body lost what it captured). **A record alias's constructor builds the record**
   (`backend.md` §4), so its application is the record literal it stands for, with its object and its
   slots (`recordOf`, §11.2), and as a function value its contract answers a new object: each slot of its
   answer is a cell it made (`ctorValue`). *Invariant: a part the construction does not name holds
   none, and a construction that cannot name its parts is `unknown`.* *Research report 147: the
   alias's constructor built a construction of its fields alone, so `a = P n [ 1 ]` had no slots, `{ a |
   k = 5 }` wrote no cell, and `a.k` read after it read 5 in place.*
5. **Project** (`project`): a step on a root extends its path; on a construction takes the named part, or
   `none` where its own place has the step and no part is at it, or `unknown` over the construction where
   its own place does not have the step (§3.4, `builtAbsent`); on `unknown` stays `unknown`; on a closure
   is `unknown` over it. *Invariant: a part's leaves are a subset of the whole's, and a step a value's own
   place does not have is no claim.*
6. **Pattern and `?`** (`bindPattern`, `evalInner .try`): a constructor pattern projects by the row of its
   constructor; **a record alias's constructor pattern is a record pattern** (`backend.md` §4): its
   argument `k` is the field the alias writes `k`-th, read out of its slot where the pattern matches
   (§11.4), whatever form binds it (`case`, `let`, `as`, a parameter, a lambda); `?` on `Result` or
   `Maybe` is the argument of the first constructor (`language.md` §6.6), any other type `unknown` over
   the scrutinee; the failure answers the scrutinee (a read), at the frame's answer place
   (`tryFailure`): where the two layouts differ it is `Nothing`, which holds nothing, or the scrutinee's
   `Err` argument at the answer's `Err`, never the success part. *Research report 147: the alias's pattern
   projected by a constructor's step, which a record does not have, so it bound nothing and its contract
   read no slot. #2595: the scrutinee itself, read at an answer of another type, put a list at a cell's
   handle and the contents below it at no location of the scrutinee, and a safe build stopped
   (`run/CellTryAnswer`, its live twin `CellTryAnswerLive`).*
   *Amended 2026-12-22 (#3082).* A scrutinee of a type with no location (`Result String Int`, `Result
   String ⊤`, `Maybe Int`) is at a place that names no constructor, so the failure is read off the
   answer's place, whose family is the scrutinee's (`checker-v2.md` §8.6): `Nothing` holds nothing,
   and `Err e` holds the scrutinee's `e`, of the answer's error type, which has no location either. Before, the
   failure was the scrutinee itself, `outside` (§3.1) at every location of the answer: a function that
   threw away the value of `_ = check k?` answered its parameter's list as a cell of no frame, every write
   of it was refused `unknown`, and a fold that threaded the answer was refused `supply`. A cell that a
   cast put in the scrutinee escaped where it was put (`narrowed`), so no location of the answer holds it.
   *`run/TryNoLocationAnswer`, its live twin `TryNoLocationAnswerLive`.*
7. **`if` and `case`** (`caseOf`, `joinVal`): the value is a `join` of the arms, each with its context; two
   arms of one `case` are never one run (`compatible`), so a holder in another arm is no holder.
   *Amended 2026-11-21 (#2594).* The arm stays on what a run takes from the join: each atom that a
   walk of the join finds in an arm holds that arm's context (`Atom.ctx`, the innermost arm it came
   through), and a call's answer, a version and every other run made of the join keep it. A later
   read is no holder of an atom whose arm is another arm of a `case` that holds the write
   (`atomLive`, in the later-read test of §5 alone): on the run where the write runs, the join was
   never that arm's value. So `ys = if c then List.set xs 0 7 else xs` read through `idl ys`, and a
   cell written in one arm and read after the `if` (§13 item 6), are accepted. Two atoms of one cell
   from two arms are two atoms of the run (`atomEql` compares the context), so neither arm's is lost.
   *Amended 2026-11-22.* An atom found through an arm of a join that an arm of another join holds is
   held on a run through both arms: where one arm is inside the other it keeps the inner one, and
   otherwise their **meeting** (`meet`, `Ctx.both`), which is live only where each of the two is
   (`ctxLive`). Before, it kept the first arm it came through, the inner join's: in two `if`s in a row
   that write one cell, what the second `if`'s other arm keeps of the first `if`'s value read as held
   where the second `if`'s write runs, and `Ref.get` after both refused that write (blind round BM,
   `twoIfsOneCell`; `run/CellWrittenInTwoIfs`). The meeting is as pessimistic or more than each arm
   alone: a run that holds the atom goes through both. A meeting keeps two arms, the innermost and
   the outermost of the way the atom was found through: a meeting of every arm on the way tells each
   way apart, and in a chain of `case`s that each answer the value before, the atoms grew as the ways
   did (`check_test.zig`'s chains: 26 s and 2.6 GB at 30 levels). Dropping an arm is the pessimistic
   side, so of three `if`s in a row, a write in the middle one is held by what the others keep.
   *Amended 2026-12-31 (#3425): of arms that tell a local's constructor, which two are kept, and
   whether a run holds the atom at all, is *A meeting keeps an arm of another local*, below.*
   **A callee's arms** (*added 2026-12-11*; `Contract.arms`, `arm_sel`, `arm_ans`, `arm_param`,
   `Check.Mod.armWalks`, `publishArms`, `Frame.applyArms`, `ctor_facts`). Two arms of a callee's
   `case` are never one run either, and a contract that is their union reads them as one: after
   `Maybe.map maybeKey (handleInput model _)`, whose `Just` arm runs the function that writes
   `model`, `Maybe.withDefault … model` reads `model`, though it answers its default only in its
   `Nothing` arm, which runs only where `map` took its own `Nothing` arm and wrote nothing.
   - **What a callee publishes.** A declaration alone in its group (not recursive), with no markup,
     whose body is a `case` on one of its parameters (the scrutinee is the parameter itself), with
     two to four arms, each a constructor pattern (not a record alias's) whose every argument is a
     variable or `_`, so that it matches every value of its constructor, or, the last alone, a
     pattern that matches anything, publishes for each arm the contract of a walk of its body that
     takes that arm only (`Mod.only_arm`, `Frame.caseOf`): the runs of the body that go through the
     arm are exactly the runs of that walk, since the `case` is the whole body. Each arm also says
     the constructor its pattern matches (`arm_sel`; the last may match whatever no arm before it
     did) and the constructor every value it answers is made with, where its answer is a
     constructor applied or one of no argument (`arm_ans`; else no fact). The arms are published
     only where one says less than the union (`Contract.eql`) or their answers are constructors
     that tell them apart. The walks of the arms come before the walk of the body, each on the
     budget the body starts from, and leave the module's counts, lines, limits and the contracts of
     the codes they solved as they found them (`armSave`, `arm_codes`); a walk of an arm that gives
     up publishes no arms. A join of two contracts has none.
   - **What a caller does with them** (`applyArms`). A call of such a callee with every argument,
     outside markup, applies it as a `case` of its own (a `case` of no instruction, `arm_case`):
     each arm's contract in an arm of that `case`, every rule of this section unchanged, and the
     answer the join of theirs, each with its arm's context. So a write one arm makes is judged in
     its arm, and a read, an escape or an answer of another arm is in another arm, which no run
     shares with it. One write that two arms make is one line, refused where either refuses it
     (`Demand.arms`). Each arm starts from the cells' versions before the call, and after it a root
     whose latest version differs between arms is their join, each in its arm (§13 item 6,
     `joinCells`), as after the frame's own `case`. *Amended 2026-12-11 (#2961): before, each arm
     started from the versions the arm before it left, so a later arm read what an earlier one
     renewed, which no run of it holds.* *Amended again 2026-12-11 (#2964):* and from the marks of
     shared handles before the call, which after it are the union of the arms' (§13 item 6, *A
     share is of the arm it is in*). The call is applied so where the arms answer constructors that tell them
     apart, or where the argument the arms match is the answer of such a call. Then that answer
     carries, for each arm a run can take, its context and the constructor it answers
     (`ctor_facts`, the answer's value itself: a constructor is never written in place). A later
     call whose arms match that value applies each arm only on the runs of the earlier call's arms
     that answer a constructor it matches: inside that arm, where it is one and the two calls are in
     one context; not at all, where there is none. A value with no fact matches every arm.
   - *The argument.* A run of the callee goes through one arm of its `case`, and does what the walk
     of that arm alone found: the contract of that walk names every cell it reads, writes, lets
     escape and answers (§5, its theorem). Where the scrutinee is the answer of an earlier call
     applied by its arms, a run that takes an arm of this call took, before, an arm of that call
     that answers a constructor this arm matches: the constructor of a value is the one it was made
     with. So that arm of this call is in that arm of the earlier one, and two arms of one `case`
     are on no run together (`compatible`). Where no arm of the earlier call answers such a
     constructor, no run takes this arm, and nothing of it is a read, an escape or a write.
     *Amended 2026-12-12 (#2966, its adversarial reviewer).* **A `?` in the answer is another
     answer.** A run through an arm that answers `Ok (second (bump m 5) ((mayFail ⊤)?))` can leave
     the body at the `?` with the failure, an `Err`: the arm does not answer the constructor it
     applies on every run. So an arm whose answer holds a `?` of the declaration (a `try` with no
     target; a local function's is its own) answers no fact (`madeCtor`, `returnsEarly`). Before,
     `pick`'s arm `A` was read as answering `Ok`, the `Err` arm of a later `withDef (pick s model)
     model` was placed in `pick`'s arm `B` alone, and `A`'s write of `model` in place was accepted
     while that arm answered `model` (in place `a 6`, copying `a 1`). It was so since the answers were
     first published (adf5181160). `run/ArmAnswerReturnsEarly` and its live twin.
   *Before, Bike Wars' `pureUpdate` (`Maybe.withDefault model (Maybe.map maybeKey (handleInput
   model _))`) was refused five times (`later-use`; `run/ArmsOfTwoCalls` and its live twin, a
   default written on the `Nothing` path).*
   - **Two calls' arms on one local** (*added 2026-12-30, #3406*; `Frame.arm_calls`, `armsApart`,
     `argLocal`). Where the argument that a call's arms match is a local of the declaration, read
     as it is (an instruction `local`), the call notes that local, and each arm the constructor it
     matches (`arm_sel`). Two arms of one context (`compatible`'s siblings) of two such calls that
     note one local and match two constructors are on no run together, as two arms of one `case`
     are. *The argument:* a run that takes an arm of such a call has, in the local, a value made with
     that arm's constructor (the callee's `case` is its whole body, and the arm matches every value
     of its constructor); a local is bound once in a run of its frame, and the constructor of a
     value is never written in place. An arm that matches whatever no arm before it did (`arm_any`)
     notes no constructor, and is apart from nothing so. Two arms that match one constructor stay
     compatible: a run takes both. The tree of contexts does not change, so no meeting and no climb
     does either; only the test of two siblings reads the note. Before, of `rᵢ =
     Maybe.withDefault (Maybe.map k (bump rᵢ₋₁ _)) rᵢ₋₁` for i = 1 to 4, an atom of `r₁` in `r₃`
     had been met with line 2's and line 3's `Nothing` arms and kept the first and the last arm of
     its way (§8.1, *Item 3, amended*): the arm of line 2, the one that line 2's write in `Just`
     leaves, was dropped, and the write was refused at line 4's read. Now line 3's `Nothing` arm of
     `map` on `k` is apart from line 2's `Just` arm. A chain over two locals (`k` and `j` by turns)
     is refused as before: dropping an arm is the pessimistic side (`run/ArmsOnOneLocal` and its
     live twin; `ownership/KeptReadsFour`, `KeptReadsFive`).
   - **A meeting keeps an arm of another local** (*added 2026-12-31, #3425*; `Frame.armKey`,
     `meetArms`, `dropGone`, `SegSum.fkeys`, `flocal`, `mixed`). The **fact** of an arm is, where it
     has one, a context, a local and a constructor: of an arm of a call whose arms match a local (the
     bullet above), the call's context, that local and the constructor the arm matches; of an arm of
     a call whose arms match the answer of such a call, inside an arm of it (`ctor_facts`), the fact of
     that arm. An arm that matches whatever no arm before it did has none. Two arms of one context and
     one local with two constructors are apart (the bullet above), and two arms of one fact exclude
     the same arms outside the calls they are in. A meeting (§8.1, *Item 3, amended*) with a join's
     arm of a fact, after the rules of nested arms:
     - where the join's arm is apart from the first or the last arm, finds the atom on no run, and
       the atom goes from the run (`dropGone`);
     - where the join's arm is of the first arm's fact and the last arm is of no fact or of another
       local's, keeps the last (it is not overwritten with the join's arm);
     - else keeps the first arm and the join's arm, as before.
     *The argument:* an atom found through an arm is held only on runs through every arm of the way
     it was found by (§6 rule 7, *A meeting*), and a run through two arms that are apart is none: so
     no run holds the dropped atom, and a run without it says what each run says. The arms an atom
     keeps are arms of its way, so the meeting is as pessimistic as before; the rule is only about
     which arm it drops, and an arm of the first arm's fact excludes, outside its own call, what the
     first excludes, so the last, of another local, is the one worth keeping. *The segments:* such a
     meeting is not a transform of item 3. Where the meeting drops an atom, the run's part is
     forgotten (`segForget`): a later producer reads the run as a `flat` segment. And a segment's
     summary keeps the facts of its first arms (`fkeys`, a bit each, and their one local, `flocal`)
     and the facts of the first arms whose last arm is of no fact or of another local (`mixed`):
     `meetPasses` refuses a meeting with an arm of a fact in `mixed`, and the meeting is split at the
     atoms the transform does not give (§8.1, *As built 2026-12-30, slice 7*). The test can only say
     no wrongly. A chain over one local makes no `mixed` atom; its atoms that a meeting finds on no
     run go, so a run there holds fewer atoms than before. Two fields keep the facts of two locals:
     a chain over three locals by turns is refused as before (*amended 2026-12-31, #3443:* the next
     bullet keeps the facts the fields drop, and a chain over any number of locals is accepted).
     *Before, of `two k j` with `rᵢ =
     Maybe.withDefault (Maybe.map k (bump rᵢ₋₁ _)) rᵢ₋₁` on `k` and `j` by turns, the atom of `r₁` in
     `r₃` came through line 2's `Nothing` arm on `j` and line 3's on `k`, kept line 1's and line 3's
     (both of `k`), and line 2's write in `Just` was refused at line 4's read; and an atom found
     through line 1's `Just` arm and line 3's `Nothing` arm on `k`, held on no run, kept line 1's arm
     and line 4's, and refused line 3's write at line 5's read (`run/ArmsOnTwoLocals` and its live
     twin).*
   - **A meeting keeps an arm of each local** (*added 2026-12-31, #3443*; `Atom.facts`,
     `Frame.factsAdd`, `factLive`, `factsPairApart`, `mergeFacts`). Two fields hold the arms of two
     locals, and a meeting with an arm of a third dropped one of them, and with it what kept the
     atom apart from a later write. Now an atom has, beside its two fields, a set of **facts**: where
     a meeting drops from the fields an arm of a fact (the bullet above) that no arm they keep is
     inside or of, that fact goes to the set. The set holds at most one fact for each context and
     local: a fact apart from one of the set finds the atom on no run, and it goes (`dropGone`). Each
     set is made once for its facts, so two atoms with one set have one `facts`, and a set and a
     fact give their set by one lookup (`fact_memo`). The facts are read as the fields are:
     - a meeting with a join's arm apart from a fact of the set finds the atom on no run;
     - an atom is live for a judge (`atomLive`) only where no arm of the judge's chain is apart from
       a fact of it (`factLive`), and two atoms are a pair (`pairLive`) only where no fact of one is
       apart from a fact or an arm of the other (`factsPairApart`).
     *The argument* is the bullet above's: an atom found through an arm is held only on runs through
     every arm of its way; a fact is the fact of an arm of its way, so a test that reads it says "no
     run" only where every run through that arm is excluded, and a set that is not made (a check
     that counts no work builds nothing, §9) leaves the fact out, the pessimistic side. *The
     segments:* no summary holds facts, so a meeting that changes atoms' facts is split at the atoms
     the transform does not give (`segMeetSplit`), and one that drops an atom forgets the run's part,
     as above.
     **The copies merge.** The copies of a cell that the arms of a `case` on a local gave, met later
     with an arm of another local, are atoms alike but for that local's fact, one for each arm: a
     chain over five locals held 8 of each atom, one for each way through the three locals its fields
     had lost. Where a run holds such an atom for each constructor that the `case`s on the local
     match (`fact_ways`: each arm of the call names a constructor, and a match is exhaustive), they
     are one atom without that fact (`mergeFacts`): the local is one of those constructors on every
     run, so the atom without the fact is held on exactly the runs that hold one of the copies. A
     merge runs after `uniqueTail` and `uniqueThin` remove a run's repeats, pass after pass while a
     merged atom may merge again, and then the repeats go once more; the replay of a kept segment
     runs the same, and the count of a fact's constructors is fixed when the fact is made, so the
     replay merges what the walk merged. Where a constructor has no copy, or a `case` on the local
     has a last `_` arm (its count is 0), nothing merges: the copies stay, each held where it is.
     *The cost:* a set is at most as long as the frame has contexts and locals of calls applied by
     their arms; a meeting adds a fact by two lookups and a unit for each fact of the set, made or
     found, so a meeting met again counts what it counted (the memo of meetings, §8, and its check
     in safe builds, §9); a pass of the merge counts a unit for each atom
     of the run and each fact of it, a lookup for each fact of a constructor, and a set made by a
     lookup for each merge, and each pass leaves fewer atoms. The facts multiply an atom's copies
     at most by the product of the constructors of the locals its fields lost, the merge takes back
     the copies that tell nothing, and the walk's budget (§8) is the one limit.
     *Measured* (Debug, a chain of `rᵢ = Maybe.withDefault (Maybe.map v (bump rᵢ₋₁ _)) rᵢ₋₁`, `v`
     over the locals by turns, `--records-in-place`): at 120 lines over 1, 2, 3 and 5 locals the walk
     counts 5.5, 7.6, 9.7 and 11.9 million units and accepts every write (before, 3 and 5 locals
     were refused 117 times each); without the merge, 5 locals held 423 274 atoms and passed the
     budget. At 240 lines over 3 and 5 locals it counts 36.0 and 44.9 million units (measured before
     #3298 made a declaration's budget 2²⁷, §8: under the old 2²⁵ such a module was too large to
     check), and it now accepts every write, where before 237 writes were refused; the 240 lines over
     3 and 5 locals run in place under `--sanitize-records` as the copying build does. Over 2 locals
     the 240 lines count 27.7 million, before as now:
     the cost of the chain grows as the square of its lines (#2963, #3298). A fact keeps an atom
     apart where the fields did not. So a later read by the kept atoms (§8) settles more of them,
     and a safe build met the miscount of #3450 (§8.1 rule D) in more programs: these reads use
     #3450's count. *`run/ArmsOnThreeLocals` and its live twin; `run/ArmsKeptRead` and
     `ownership/ArmsKeptClosure`, two programs of the review, which a safe build without #3450's
     count stopped.*
   **A callee's answers** (*added 2026-12-22, #3084*; `Check.Mod.ansCase`, `ansMask`, `ansWalks`,
   `publishAnswers`, `Mod.only_ans`, `ans_can`, `Frame.ansCan`). A run answers one constructor, and
   a contract that is the union of the runs reads a write made on the runs that answer `Ok` as made
   on those that answer `Err` too: `apply bank k = ok = (if k > 0 then Ok k else Err "bad")?; Ok
   { bank | log = List.push bank.log … }`, whose caller's `Err p → { bank | log = List.push bank.log
   p }` writes `bank` again, was refused `later-use`, and so was a `pop h = case List.head h.items
   of Nothing → Nothing; Just top → … List.set h.items …` whose caller's `Nothing` arm reads `h`.
   - **What a callee publishes.** A declaration alone in its group (not recursive), with no markup,
     a function whose answer is a `Result` or a `Maybe` and whose body is no `case` of the arms above
     (`armCase`), publishes two arms: for each constructor of its answer, the contract of a walk of
     the runs that answer it. Which runs can answer which constructor is read from the body's
     **tail**: the body, the answer of a `let` in the tail, each arm's answer of a `case` in the
     tail. A tail expression that is a constructor applied, or one of no argument (not a record
     alias's), answers that constructor; a `let` answers what its answer does, a `case` what its arms
     do; any other expression any constructor; and a `?` of the declaration anywhere in it (a `try`
     with no target, as in *A `?` in the answer is another answer*) answers the failure, `Err` or
     `Nothing` (`ansMask`). The walk of constructor C (`only_ans`) is the walk of the body with two
     cuts, both only in the body's own frame and its tail: an arm of a `case` that cannot answer C
     is not walked, and where no arm can, the `case` answers nothing after its scrutinee; a `let`
     whose answer cannot answer C walks its bindings up to the last that holds a `?`, and not its
     answer (`Frame.letCut`). A code binding (a local function or a lambda bound to a local)
     after that `?` is still walked, with every binding after it: an earlier code can name it. In
     the walk of the failure, where that last `?` tests a call (`x = (f a)?`), the call is applied
     by those of its arms that can answer the failure alone (`fail_only`, `Frame.triedCall`,
     `applyArms`): a run that answers the failure and reaches that `?` leaves there, so the call
     answered the failure. The
     arms are published only where the body can answer each constructor, some tail expression
     cannot answer one (`ansCase`), and one arm asks less of some location than the union does: no
     write, escape, hand to a function that can write it, escape before a write or mark of a cell's
     handle where the union has one (`lessDemand`). Arms that differ only in what they answer or read
     would cost each caller two applications for no write it could accept: a callee handed to a
     function and walked at its instance there (`Make.batchIn` of the `Gpu` platform) is applied
     on each of that walk's runs, and `browser/gpu/Batches` passed its budget so. Their
     `arm_ans` are the two constructors, which tell them apart; they match no parameter
     (`arm_param` is `arm_any`, and `arm_sel` is `arm_any`), so no fact of an argument selects
     them. The walks come before the walk of the body and leave the module as they found it, as the
     arms' walks do (`armSave`; the codes they solved are forgotten, `arm_codes`).
   - **What a caller does with them** is what it does with the arms above (`applyArms`): the call
     is a `case` of its two arms, and its answer carries the constructor of each (`ctor_facts`).
   - **A `case` of the caller on such an answer** (*the same day*; `Frame.caseOf`, `caseCtxs`). The
     facts that a call applied by its arms leaves on its answer are read by the frame's own `case`
     too, not only by a later call. An arm whose pattern is a constructor's (not a record alias's),
     whatever its arguments' patterns, is taken only on the runs that answer that constructor; an
     arm of a variable or `_` only on those that answer a constructor no arm before it matches whole
     (a constructor's pattern whose arguments are each a variable or `_`). Where, for every arm,
     exactly one arm of the call answers such a constructor (or answers no fact, `arm_any`) and its
     context is the `case`'s, each arm of the `case` is inside that arm of the call; else none is,
     as before. Never some: two arms of one `case` are apart only as arms of it (`compatible`), and
     an arm left in the `case`'s context beside one inside an arm of the call would be read as on
     one run with it. This holds of the arms above as of these: a value is made with one
     constructor.
   - *The argument.* A run of the callee leaves its body at one return point, the end of the tail or
     a `?` (§5.3), and answers the constructor that point answers: a `?` answers the failure, a tail
     expression that is a constructor applied answers it. So a run that answers C went, at each
     `case` of the tail, through an arm that can answer C: through another, every return point it
     can reach answers another constructor. And at a `let` of the tail whose answer cannot answer C,
     it left at a `?` of a binding: it ran no binding after the last that holds one, nor the answer.
     So the runs that answer C are runs of the walk of C, and its contract names every cell they
     read, write, let escape and answer (§5, its theorem). A run of a caller's arm whose pattern is
     made with D received a value made with D, from a run of the callee that answered D, which is a
     run of the callee's arm of D; the callee's arm of another constructor is on no run with it
     (`compatible`). **The live twins** write before the `?`: `apply bank k = b2 = { bank | log =
     List.push bank.log … }; ok = (…)?; Ok …` writes `bank` in a binding before the last `?`, which
     the walk of `Err` walks, so the caller's `Err` arm, inside that arm, reads what it wrote, and the
     write is refused; so is `pop`'s push before its `case` (`run/AnswerArmsTry` and
     `run/AnswerArmsHead`, and their live twins). *Before, finUse's `apply` (eight `?`s) was
     rewritten to answer `Bank × Maybe Problem` and its `Heap.pop` as `peek` and `drop` (the
     first-time-user study, 2026-12-22).*
8. **Loops** are recursion and the worded loops of `core/`: a function handed to a callee flows to the
   callee's contract for it (`flow`); where the callee hands the function its own answer (a fold), the
   answer must be the function's own (`answerOwn`), because the callee hands it back as a parameter that
   the function may write. Its own means that no other holder of it exists, and every holder that the
   function's contract can name is a source of the same cells somewhere in that contract: so the answer
   is its own where each source of it is a cell the function made whose site has no escape bit, is at no
   other result location and is in no supply to a function (`freshOwn`), or a parameter handed `free`
   that the function did not let escape, answers at no other location, and handed to no function that
   keeps it (`handedBack`), or the answer of a function that it captured which passes that answer on
   once. *Report 118 §4.5: the text asked "did not let go" of a parameter only, and a new list that the
   function put in a `Ref` and answered came back as `own`. A cell the function made is one source
   among the others, and the same three facts are read for it.*

   **Every holder the contract names** (*amended 2026-12-08, #2833*; `srcMeets`, `namesSrc`,
   `renewNames`). A source of the answer is own only where no other holder of the same contract
   names it, and the holders a contract names are its escapes, its other result locations, what it
   hands a function (`Fn.supply`) and what it leaves in a cell it is handed or captured (its
   renewal, §13 item 3). This holds for each kind of source alike: a cell the function made
   (`freshOwn`), a parameter (`answerOwn`'s parameter source, `paramOwn`), and the answer of a
   function it is handed or captured (`passesOn`: "passes that answer on once" — a cell that holds
   it is a second holder). A holder names a source where it names the same cell (the same site,
   parameter or function) at the source's location, or at a location above it, which holds it: a
   write of the answer, or of a part of it, is seen through a cell that holds the written one or a
   cell above it. A holder of a location below holds a part, which is a source of its own at its own
   entry and is asked as such (`answerOwn` reads each entry the write reaches, `answerSrcs` each
   entry it reads), so a cell that keeps a copy of the answer, whose items are the answer's, is no
   holder of the answer itself. Every reader of a contract's sources that decides
   "own", "fresh", "stored" or "handed on" reads this one relation (`namesSrc`: `freshOwn`,
   `paramOwn`, `passesOn`, `answerOwn`, `storedInParam`, `handsSrcOn`, `keepsParam`); a location
   the contract cannot place meets every other (the pessimistic side). Each of these holders, and the
   escape bit of a `fresh` source in each, is the whole body's, decided where the contract is published
   (§4.2, *A fact about a cell is decided at publication*, #2841). Two result locations are
   compared by location, as before: the answer's root at `.0` and its items at `.0[*]` are one value
   answered once. *Before, `passesOn` read no renewal, `answerOwn` read none for a parameter source,
   and the others compared the entry alone. `g = λc → (p = k ⊤; Ref.set c p; p)`, whose answer the
   holder `editAns2 f c = List.push (f c) 7` writes since the amendment *A write of what a function
   parameter answers* below, wrote the list the cell still held, as did `Ref.modify`, `Ref.update c
   λ_ → p`, a captured closure that runs another and a function the holder hands it; with no helper,
   a `List.foldl` over cells whose callback stores the answer of a captured function, or its own
   written accumulator, in the cell it is handed and answers it, and one that stores the first item
   of a list it answers, which the next run writes (`run/StoredAnswerHandedBackLive` and its forms,
   `browser/inline/RecordStoredAnswerHandedBackLive`; their dead twins, which keep a copy in the
   cell).* What it does not cover yet: the renewal refuses the answer even where nothing reads the
   cell after the write, since the holder writes in its own frame, where the caller's later reads
   are not seen (#2836), the cost `freshOwn` pays already.

   **One cell at two places of the answer, where the write reaches it** (*amended 2026-12-06, #2570*;
   `Contract.dup_at`, `Frame.markShared`, `fedDups`, `answerOwn`, `answerOfCode`). The answer comes back as the
   function's parameter, whose locations its walk read as apart, so a cell at two places of the answer
   is one cell at two places of that parameter. Two things follow, and each is a rule:

   - **The write.** A write of the parameter at a location W changes the cell at W, and so it is seen at
     another place where that cell is at one: where W is `twice` or holds a cell that another location
     holds, or where a location above W is (the cell above holds the written one, so the written one is
     reached through each place of it). A cell at two places strictly below W is no cell that the write
     changes, unless the write is deep (a wide location: every cell below it); a write of that cell is a
     write of its own location, tested in its turn. So `finish` names the locations of the result at
     which a cell can be at two places (`dup_at`): each that is `twice`, and, where a cell can be at two
     locations, each that holds an atom of the root and the entry of an atom of another location
     (`markShared`; two atoms can be one cell only then, so the list is a superset, read over the merged
     runs of the result's join, a superset of each value's). `answerOwn` refuses the answer at a written
     location only where a named location meets it, is above it, or, for a deep write, is below it. A
     contract with no such list (a worded row, a pessimistic contract, the copy of a decoded answer)
     names every location, as `nonlinear` did. The list is then closed under the runs that follow
     (`fedDups`): a run moves the cells it is handed, and its claim that two parts of the handed
     parameter are apart (the parts of a list pattern, §4.4) does not hold at a named location. So each
     result location that the function fills from a location of a parameter the answer is handed at, at
     or below a named one, or from the answer of a function (which can hold what it was handed), is
     named too, to a fixed point; where the answer is handed at another layout than the result's, every
     location is. *Review of 2026-12-06: `[ x, x ]` at one location, split by the next run with
     `[ u, v, …_ ]` into two locations, and one of them written by the run after (`run/FoldDupAtWriteLive`'s
     `moved`).*
   - **The claims.** The function's claims about its result (`twice`, `linear`) were made for
     parameters that are apart, and in each run after the first the parameter is the answer of the run
     before. A cell at two locations of one run's answer can then be put at one summary location twice
     by the next run (`( x, List.push (List.push s prev) x )`: `x` at `.0` and in `.1`, then `prev`
     is `x` and goes into `.1` again), which no atom of the holder shows: one atom names both. So
     where a holder hands a function the answer of a function and the function's contract is
     `nonlinear`, its answer read in the holder is `twice` at each location (`answerOfCode`, the rule
     of *The claims of a call whose arguments are not apart*, §4.4).

   *Before, any cell at two places of the answer refused the answer where the function wrote it, and
   that refusal also kept the claims of the second item true: a dictionary of lists whose callback
   writes the dictionary alone, read through `Dict`'s type variable `v` at both of its levels
   (`bench/corpus`'s `DictExtra.groupBy`, `invert`), and a board whose cells' fields `Record.copy` put
   twice below a list the callback writes (Sternhalma's `setupBoard`), were refused `supply`
   (`run/FoldDupBelowWrite`; its live twin `run/FoldDupAtWriteLive`; the claims: `run/FeedbackPrevTwice`'s
   element write is refused `element` now that its fold is accepted).*

   **The claims, where the list names the locations** (*amended 2026-12-28*, #3300; `answerOfCode`,
   `claimUnder`, `fedDups`). The second item does not need every location. A cell is at two places of
   one run's answer only at the locations `dup_at` names, and a later run puts it at two places only
   where it fills a location from one of those: the closure `fedDups` makes for the write (above). So
   where the contract has the list, a location of the answer read in the holder is `twice` where a
   location of the closed list is at it or above it (the cell above holds the cells below it). Every
   other location keeps the claims. Where the contract has no list, or `fedDups` gives none (a held
   function, a parameter handed the answer at another layout), every location is `twice`, as before.
   The closure is made once for each question, and each scan of the layout it makes is work (§8).
   *Before, a fold whose callback answered a ball, the world and the signals, where a signal held
   `Record.copy ball` and so the ball's list, answered every location `twice`: the world's sparks,
   which no run put at two places, were refused `element` where a burn-down after the fold wrote
   them (`run/SignalCopySharesList`; the Ball machine's `Physics.step`). The ball's list, at two
   places of each answer, stays `twice` (`run/SignalCopySharesListLive`).*

   **A question in work is one part of the answer** (*amended 2026-12-06, #2770*; `answerOwn`,
   `ownSupply`, `Seen`). The test that the answer is the function's own follows each source back
   through the runs: a parameter source asks what the holder hands at that location (`ownSupply`),
   and where that is the function's answer again, it asks the answer at that part (`answerOwn`). The
   test is the largest solution, so a question already in work is taken as `own`: a cell that only goes
   round in the answer is tested where it entered it, in the run that put it there. A question is
   all that is asked, and nothing less: the entry of the holder's layout, the part below it that is
   asked (one result location, or every location the entry meets), and whether the write is deep. A
   fold's accumulator is a type variable of the fold, one wide entry of the holder's layout that
   names every part of the answer, and each part (`.0`, `.1`, `.0[*]`) is its own question.

   This is what keeps §4.4's claim for a parameter that the holder feeds back. In each run after the
   first, the parameter is the answer of the run before, and the run reads its parts as apart (the
   parts of a list pattern, a constructor pattern, two locations of the parameter). A cell can be at two
   places of it only by one run's answer, which `dup_at` names (above), or by two runs that each put
   it there; and each cell a run writes, or moves to a location a later run writes, is followed back
   through each run to where it entered, where it must be a cell that run made or one the holder
   handed `free` in that run: each is new in its run (a cell handed at two places is refused at the
   holder, §5 test 1). A capture, a top-level value and the answer of another function are not, and
   are refused there. *#2770: keyed by the entry alone, the question of `.0[*]` — asked because a run
   moved an item of `.0` to `.1` with a list pattern, and a later run wrote `.1` — read as in work
   once the question of `.1` was, and was never asked. A captured list that each run pushed into `.0`
   then came back twice, the pattern's parts read as apart, and the write changed both. So did a
   captured list in `List.foldr`, one list at two items of the input list (`[ c, c, … ]`, a
   parameter handed it, `List.repeat`, the values of a `Dict.foldl`), and, with no pattern at all,
   the one captured list moved to `.1` and written there; also in a fold the program writes, and
   with the parts held in a constructor (`run/FoldCaptureComesBackLive`; its dead twin, a list each
   run makes, `run/FoldCaptureComesBack`). So did a record split the same way whose field the later
   run wrote, which `browser-inline`'s build writes in place, and there printed a wrong answer
   (`browser/inline/RecordFoldCaptureLive`; its dead twin `RecordFoldCapture`).*

   *Amended 2026-12-06, #2771.* The function is part of the question too. A join of functions that the
   test reaches (`fnsAnswerOwn`: a function a callback captured, one the holder hands it, one held in a
   value) asks each arm at the holder's one use, and each answers its own or not by its own contract: the
   key holds the code and its captures (`Seen`), as the expansion's key does. The same holds of the
   least fixed point of what a function answers (rule 2, `answerOfCode`, `SrcState.visit`): a result
   entry is asked for one part of the holder's answer below it, and reads the part of what the holder
   hands at the same place (`answerSrcs`, `answerPart`), so that part is part of the question. Every
   other fact the expansion of an entry reads is in its key (the use, the held use, `held_level`, and
   its scope, `whole` and `below`, which choose the entries asked and whose `whole` a question nested
   where its source is not deep inherits: a question asked with a scope is asked with each smaller
   one, and met again with a larger one it is another question, *#2772*; bench/corpus's
   `DictExtra.filterMap` meets its callback's answer in work with a larger scope, where before it
   read as in work and its parts below were not asked), or is set before a question nested in it (the part asked above the entry,
   `suffix`), or falls only to the lost answer (`depth`, more than 24
   answers in work), which holds every cell the question can. A question asked and finished is not asked
   again beside it (§8: a DAG of answers is read in its size), so its cells are in the part that asked
   it first: a part that meets one is not apart from the others (`SrcState.beside`, the tests of two
   parts in `expandSrcs` and `answerSrcs`; each part's mark is passed up to the expansion that asked,
   not the last part's alone, *#2772*), and each path of a callee, whose atoms are read in that
   path's context alone (`tagPaths`, §13 item 13), asks its questions anew (`renewHandleOf`).
   *#2771: keyed by the entry alone, a
   holder that hands `.1` of the items of its function's first answer at `.0` of its second call's
   argument, and answers `.0` of the second answer, asked `same : a → a`'s one entry for `.0`, found
   the question of `.1` in work, and never found the list at `.1` of its argument that the answer is:
   a push in place changed it (`run/AnswerPartAskedLive`, with a loop that swaps the parts; the record
   form printed a wrong answer in `browser-inline`'s build, `browser/inline/RecordAnswerPartAskedLive`;
   their dead twins `AnswerPartAsked` and `RecordAnswerPartAsked`). Keyed without the code, the second
   function of `h = if flag then λa → a else λa → c`, which a fold's callback captured and answered as
   `h (List.push acc x)`, read as in work once the first was asked, and each later run wrote `c` in
   place (`run/FoldJoinArmLive`, with a fold the program writes; `browser/inline/RecordFoldJoinArmLive`;
   their dead twins `FoldJoinArm` and `RecordFoldJoinArm`). Asked once for all the paths, the expansion of `f`'s
   answer on the second path of `fill`, which stores it in `r1` on both paths and in `r2` on the second, read
   as done and its part held nothing: `r1` held the answer only in the first path's context, and a
   push onto what `r2` holds was accepted while `r1` was read after (`run/RenewPathsAnswerLive`;
   `browser/inline/RecordRenewPathsAnswerLive`; their dead twins; found by the review of this fix).*

   **A fold inside the function** (*amended 2026-12-07, #2570*; `passesOn`, `keepsParam`). The answer
   of a function `g` that the function captured is its own where the function passes it on once: at
   the same location, at no other location of its result, and handed to no function, since a function
   handed it can keep it. One function is the exception: `g` itself, at a parameter that `g`'s own
   contract keeps nowhere (no location of it escapes, is left in a cell, or is handed to a function).
   That is a fold inside the function (`countNote note counts = Set.foldl note counts count`): the
   inner holder hands each run's answer to the next run. The run that is handed it reads it, writes
   it or answers it, and a cell that it answers is asked again by the inner use (`answerOwn` of `g`,
   whose parameter sources ask what the inner holder hands there, the answer of `g` among them, a
   question in work). A cell that `g`'s run only reads is held by no one after that run, so the
   answer that holds it has no other holder; a cell that the run writes is a write of what the
   inner holder hands it, judged in the frame that makes that call (`OwnSink`, which refuses where
   the holder reads it after: not `free`). Where `g` keeps the parameter, a holder that answers
   `g`'s first answer after it handed it to `g` again answers a cell that `g` keeps, and it is
   refused as before. Where the walk does not know `g`'s code (the frame's own function parameter,
   a function held in a value), no contract says what it keeps, and the rule does not apply. *Before,
   any hand-off refused the answer, and `bench/corpus`'s `NotesApp.allTags`, a `Dict.update` in a
   `Set.foldl` in a `List.foldl`, was refused `supply` (`run/FoldInsideCallback`; its live twin, a
   `g` that keeps its parameter in a cell, `run/FoldInsideCallbackLive`).* What it does not cover
   yet: a `List.foldl` over a list accumulator through a captured `g`, whose answer the outer
   function reads through the fold's type variable at every location of its result, is `nonlinear`
   and refused by the first item above (#2819).

   **A write of what a function parameter answers** (*amended 2026-12-07, #2550*; `asksOwnAnswer`,
   `Fn.ans_own`). A frame that writes the answer of its own function value (a parameter's, a
   capture's, or one held in a value below a parameter or a capture) writes a cell that the function
   chose. The frame cannot judge it: the function is its caller's. So the write asks the caller that
   what the function answers is its own, the question a fold asks of its callback's answer: the
   draft is `ans_own`, the caller that knows each function there judges it (`answerOwn` of each entry
   of the answer that the write reaches, below; rule 2's *What the holder hands back*), and a holder that does not know it refuses
   (`asksOwnAnswer` in the frame, `flowUnknown` and `flowCode` at a lost use or at `top`). The frame's
   own tests of §5 (other operands, escapes, later reads) still judge the write against its holders
   of the answer. Its holders of what it handed the function are judged by the caller: an answer that
   is a parameter the function was handed is its own only where the frame hands it `free` (it reads
   it no more after the call) and its source is own in turn (`ownSupply`). A cell the function
   captured, a top-level value, a cell it lets escape or keeps in a cell, and a value the frame reads
   after the call are refused there. The line rests on the caller's hand (§5.2: `param`). *Before,
   every such write was refused `call`, and `bench/corpus`'s `NotesApp.editNote`, `{ edited |
   updatedAt = model.now }` of `edited = f (Record.copy note)`, was refused (`run/ParamAnswerWritten`,
   `browser/inline/RecordParamAnswerWritten`; their live twins `run/ParamAnswerWrittenLive`, five
   other holders, and `browser/inline/RecordParamAnswerWrittenLive`).* What it does not cover yet: a function
   held in a value is called as unknown code is, so what the frame hands it escapes there, and its
   answer is the frame's own only where it is a cell the function made; and where
   the cell written is one the frame made and handed the function, a read of the call's answer later
   in the caller's body is a later read of the written cell (#2820), as where the function writes
   it.

   **The entries the write reaches** (*amended 2026-12-23, #2821*; `Fn.ans_own_at`, `askOwn`,
   `askOwnFrom`). The question is asked at the entries of the answer the write reaches, as the fold
   asks its callback's answer at the written part: the written entry, each entry above it (a cell
   there holds the written one, and another holder of it reaches the write through it), and, where
   the written entry is wide (a write there writes every cell below it), each entry below it. An entry
   beside the written one, or below a written entry that is not wide, holds a cell the write does not
   change: a write of it is a write of its own entry, which asks it in its turn. `Fn.ans_own_at` names
   those entries, one for each entry of the answer; where a draft is asked through another function's
   use (a use that hands the answer of a function it is handed to a writer, `fnsAnswerOwn`,
   `flowDraft`), the entries that use names go into the draft where the two answers have one layout,
   and every entry where they do not, or where the use names none (the pessimistic side). *Before,
   the caller judged every entry of the answer: `bench/corpus`'s `NotesApp.editNote`, whose `f`
   answers a `Record.copy` of a note whose `tags` the history shares and whose write is `{ edited |
   updatedAt = model.now }`, was refused at `TogglePin` for the `tags` it does not write
   (`run/ParamAnswerWrittenEntry`; its live twin `run/ParamAnswerWrittenEntryLive`, where the write
   is of the shared part).*

   **A function parameter whose answer the function lets escape** (`Fn.ans_escapes`) can answer what the
   holder hands it, at any depth: so what the holder hands at that parameter escapes where the
   function meets the holder, as where the function lets the parameter itself escape (`flowCode`).
   The answer of the frame's own function parameter holds the function itself (`ownAnswer`, as
   `callParam`'s does). *Research report 165: only the parameter's own flag was read, and `List.map [
   λ⊤ → y ] λq → Ref.set holder (q ⊤)` let `y` be written in place while a top-level cell held it
   (`run/CallbackAnswerKept`).*

   **What a function in a default location may ask.** The code that runs a function in a default
   location (`flowCode` with `top`, a holder that lost it, a partial application) runs it at any time,
   any number of times; it hands each parameter a value with no claim, each function parameter a
   function in the default state (which keeps what it is handed and runs at any later time), and it
   keeps the answer. Of the facts a contract carries, two ask something of the code that runs it, and
   both are refused there: a written parameter location (`writesOwn`), since the value has no claim;
   and a function parameter whose `Fn.rewrites` is set, since the function there keeps the cell that is
   written after (`defaultParams`). The other facts ask nothing: a read; an escape; an answer, which
   the default keeps; what it hands a function parameter, `free` or not, which escapes, since the default
   writes nothing; whether it calls it; a captured function, which goes to the use the two
   contracts compose to (`flowCaptures`). `rewritesOf` is false at `top` as a derived fact, not a
   default: the default hands only cells outside every frame, so it writes no cell after it handed it.
   A holder that lost it is not the default in this: where it wrote a cell after it handed it there
   (`rewritesOf`), it asks of the function what a holder that calls it asks (rule 2, *A holder that
   loses it*; #2862).
   *Invariant: a function in a default location asks nothing and keeps what it is handed (`flowUnknown`,
   `flowCode` with `top`, `defaultParams`).* *Research report 124 F2: the text said "asks nothing", the
   code asked only `writesOwn`, and a function that wrote what it had handed its callback was accepted
   in a `Ref` or as a command's body.*
9. **Recursion** (`Check.solveGroup`, `solveCodes`): a group starts from the contract with no flag and no
   source and is walked until no contract changes; contracts only grow (`Contract.join`), so the last
   round's verdicts stand on the least fixed point. Each round walks the members callees first
   (`groupOrder`): a depth-first walk of the group's own calls, from each member in the order of the names,
   each member after the members it calls, the calls of a body in the order it writes them. The order reads
   the names and the bodies, never where a declaration stands in the module, so how many rounds a group
   takes, and whether it settles, does not depend on the order of the declarations. *Research report 141:
   in the module's order a ring of 40 functions written callers first moved its contract one member a
   round and did not settle in 64; reversed, it settled in a few.* A function value declared with no parameter,
   whose body is a lambda of its signature's arity, starts from its signature's bottom contract
   (`Check.bottom`), as a function does: with no
   contract at the start, a member walked before it read it as unknown code, and what escaped then stayed.
   Fresh names of drafts are bounded (§4.2). A member
   whose walk gave up has no contract in that round and after. A group that has not settled after 64
   rounds publishes no contract for any member (§8): a contract of a round before the fixed point says
   less than the group does. The rounds of a member share its one step budget (§8): a member past it
   stops the rounds, and no member publishes a contract.
10. **`foreign` and the rows of `core/`** (`Check.wordedContract`, `Check.wordedFn`): a declaration with
    ownership words is not walked; its words are its contract, a trusted row. A result the words do not
    describe is `undescribed`: `outside` (no frame may write it) and every cell of every parameter at any
    place (`nonlinear`). A function parameter the words do not describe is handed every cell of every
    parameter, not `free`. The word `fresh` names one site, `0`, for every location of the result: it says
    that the cells are new, not that two locations hold two of them, and a row builds no run (§4.4), so
    `(n) => { const r = {}; return {a: r, b: r}; }` is as true of `fresh R × R` as two objects are.
    `fresh exclusive` names one site for each location (a builder's storage and its elements are two
    cells), since `exclusive` says that no new cell is at two places or two paths; so do `cellnew` and
    `cellempty`, whose handle is one new cell. `copyof` and its kin name one site, the new list. *Before
    research report 156 every `fresh` row named a site for each location, so the two parts of such a pair
    were two cells, and an update of one was accepted while the other held the record
    (`run/WordedFreshShared`).* A `foreign`
    with no word has no contract: unknown code. *The missing fact is the pessimistic one.* A word that
    puts a parameter's location in the result (`returned`, `stored`, `elementof`, `taken`,
    `builderdone`, the elements of `copyof`) puts it at the result's location of the same place (for
    `stored`, of the result's element, where the value is of the element's type, and at every element
    location where it is not: §4.4) and,
    where the parameter's location is wide, at every result location below it (`Check.holdsAt`, §3.4):
    a word that matched the place alone gave the locations below a wide entry no source. No row of
    `core/` or of a platform has such a pair today (research report 146). A location of a parameter
    that no location of the result holds is at every one of them, for `builderdone` as for
    `returned`; the wide storage of a `copyof` parameter (one of a type variable) holds its elements
    too, so it is read as one; and the answer of a function parameter that holds a cell, where no word
    (`returned`, `stored`, `aliased`) puts it in the result, escapes (`Fn.ans_escapes`). No row has any
    of these today either (research report 148).

    **A word that puts a location in a result with no location to hold it lets it escape**, as a
    walked cast does (`narrowed`, §3.4): `returned a → Int`, `stored a → ⊤`, `aliased a → Int`,
    `elementof Int`, `taken Int`, the elements of `copyof Int`, a storage that `concatenated` or
    `prepended` puts in a result of no storage, and `builderdone` at a result of no location each set
    the escape flag of the location (`Check.wordedContract`, `intoElems`, `elemsToElems`, `selfToSelf`);
    a function parameter's answer that `returned`, `stored` or `aliased` puts in such a result escapes
    (`Fn.ans_escapes`). So does a location that a result location holds where a part of the result
    below it has no location and the location is wide, so its cells can be there (`returned a → a ×
    Int`, whose JavaScript answers `{a: a, b: a}`; `stored a → List a × Int`; `returned a → { l : a,
    n : Int }`), unless a wide location of the result holds it whole (`Check.placedSafely`; `aliased`
    and an answer anywhere, `placedAnywhere`). A word that puts a wide location at the place of
    another type (`returned a → b`) casts (`Contract.casts`, `Check.castsAt`, §3.4): another type by
    the types of the store, not by the places, since every type variable is one place (`a` and `b`,
    `List a` and `List b`); `stored` at the place of the result's elements, `elementof`, `taken` and
    `builderdone` likewise, and `aliased`, which puts the location at any place, casts where the result
    has a type variable of another type than the location's (`aliasedCasts`). A row that casts answers
    its parameter at or below its answer, at a depth no word names: its call is no identity, however its
    caller fills the variables in (`run/CastRowSameLayout`: `returned a → b` read at `List Int → List
    Int`, JavaScript `(a) => [a]`); `Js.from` and `Js.to`, which cast by their types, are identities by
    the code the build writes (§3.4, *What a value was made from*). Safe builds read the words and the
    types again (`Check.checkWordedCasts`, §9). No row of `core/` or of a shipped platform casts that
    did not before (research report 151): `Js.from`, `Js.to`, `Ref.update` and `Ref.modify` cast by
    their places already, and `Task.raceOk` (`many aliased List (⊤ → Result e a)`) casts now. The
    JavaScript value is what the word says it is, and a cast reads it back; "at
    every location of the result" is at none when there are none, and a location placed nowhere was
    gone. A result of no location that no word describes holds no parameter: each parameter has a word
    that does not put it there (`List.length : borrowed List a → Int`), and those words are the
    positive facts. Only the result word `unknown`, and an element a word names that the list's layout
    cannot place, make every parameter location escape there, where the result has no wide location
    at its root that holds them (`undescribed`, `placedAnywhere`). Safe builds check each
    row: every location a word puts in the result is a source of some result location or escapes
    (`Check.checkWordedPlaced`, §9). The rows of a type variable that a caller reads at a type of no
    location are §3.4's: the call lets what it cannot place escape. No row of `core/` or of a shipped
    platform has a result of no location with such a word (research report 150).

    **A row's summary location is `twice` unless a word states positions** (§4.4, *A worded row builds no
    run*; research report 156): the words say where a location goes, not how many times, so only the
    words whose definitions name positions — the same place for `returned`, `builderdone`, `copyof`,
    `concatenated` and `prepended`'s list, one store for `stored` beside the one `written returned` parameter, where it and the result are
    lists at their roots, and for `prepended`'s item, each a value of the element type at the result's elements, and `exclusive` — leave a
    summary location of the result without `twice` (research report 157: `stored` beside a `written
    returned` record states no position). Safe builds check what the marker did with that reading
    (`Check.checkWordedTwice`, §9). No row of `core/` or of a shipped
    platform changes a verdict (every demand of the 2 856 ownership roots has the verdict it had).

    **A taken element holds what its list's element held** (*amended 2026-12-23*, #3100). `taken` says
    that the element a row hands out is apart from every other position of its list, and the row's
    obligation (`List.traverseAt`'s) says that the body reads the list only through the row, once for
    each position. Both are facts of **the list's own cells**. They say nothing of a cell that the
    element shares with another holder of the frame: the item `Node b` of a literal holds `b`, which
    the frame names through `b` too. So the call's entry is `taken` (a new name, with its own atom),
    its run is every cell the element held, and the frame's tests read the run but for the atoms of the
    list argument's own root (`REntry.own_n`, `Frame.takenOwn`; `rootLeaves`, `rootReach`,
    `runEntries`, `runsReach`, `entryReaches`, all through `REntry.readLen`): those atoms are the
    position the obligation covers, and the run's other atoms are compared as a `version`'s are. Only a
    parameter or a root the frame made has such atoms, which no holder names but through the
    list. A capture does not: its cells are the outer frame's, which holds them through other names, and
    a closure may run more than once, so an element taken out of a captured list and written is read
    whole (`twice λ⊤ → List.length (List.push (takeAt b 0) 5)` writes `b`'s element twice;
    `run/TakenCapturedWritten`). The answer of a function parameter does not: its one atom stands for every cell the function
    answers, a cell the frame handed it among them (`h f b = List.set b 0 (takeAt (f b) 0)` with `f =
    λx → [ Node x ]`), and neither does a callee's new cell. A list argument of such a root, or that is
    no one root (a join of arms, a value of no location), has no own atoms: the whole run is read. The
    rule rests on the row's obligation, which no rule checks: a body of `core/` or a platform that calls a
    `taken` row and then reads the list at that position again before it puts a new value there, or
    reads the list through another holder it made before the call (`ys = List.reverse b`), or answers
    or keeps the list while that position still holds the element (`f a = { t = takeAt a 0, …, a }`:
    its caller reads the position again), is a false row (rule 10). `core/`'s loops answer a new list
    or an accumulator: they hand the list only to their next step, at the next position. Where the list is a parameter of the frame, as in every loop of `core/` that calls
    `traverseAt`, the run is the parameter's atoms alone, and no verdict changes. The contract's sources
    (`atomSrcs`) and the marks of the parameters (`markAtoms`) walk the whole run, as before. *Before,
    a `taken` entry's run was read by no test: an element that held the list a write wrote was apart
    from it, so `List.set b 0 (takeAt [ Node b ] 0)` was accepted and in place `b` held itself
    (`ownership/core/TakenTree`, `run/TakenHoldsWritten`), and a push onto an element taken out of
    `[ x ]` was accepted while `x` was read after (`run/TakenWrittenHeld`). Their safe twins are
    `run/TakenHoldsWrittenApart` and `run/TakenWrittenHeldDead`; the sweep is
    `bench/ownership-sweeps/taken-holds.mjs`. No user program reached it: the frames that call a
    `taken` row are `core/`'s loops, whose list is a parameter, and a caller reads their contracts.*

    **The obligation of a taken row's caller is checked** (*amended 2026-12-24*, #3107, blind round LA,
    fault F1). The paragraph above rested on an obligation that no rule checked, and its last sentence was
    false: any platform may declare a `taken` row, a program may call it, and so may a platform module's
    beni body, whose accepted writes run in place (§7, #2569). A caller that took one position twice
    (`t1 = takeAt b 0`, `t2 = takeAt b 0`, a push onto `t1`), or read the list again after the write
    (`elemAt b 0`, `List.head b`, `List.map b List.length`), or read it through another name (`c = b`, a
    pattern's `[ _, …rest ]`, `keep b`), was accepted, and in place it answered `3 3` where a copying build
    answers `3 2`. So the run's atoms of the list's own root are left out of the tests only at a call that
    **meets the obligation**, a fact of the declaration's code that the checker reads (`Taken.meets`), in
    `core/`, in a platform module and in a program alike:

    1. The row has two parameters, the list and an `Int`, and its **position is its second argument**:
       the element it answers is the one at that index, and at an index outside the list it answers no
       cell of the list (a view's row reads no cell of its base outside the view). That is what "once for
       each position" counts, and the row asserts it as it asserts `taken` (both `traverseAt`s are `a[i]`,
       handed only base arrays at their own indices). On a platform's row, `foreign` or with a beni body, this is
       the platform author's word, and a false one is the platform's defect (*The words are trusted*,
       amended 2026-12-25).
    2. The call is in the body of a top-level declaration, outside every lambda and local function,
       and its list is that declaration's parameter `p`, bound by a variable pattern and named as it is.
    3. Every other mention of `p` in the body is one of these, outside every lambda and local
       function: an argument of a row whose contract only reads it, and only at locations that name one
       value, and whose answer holds no cell of its arguments (`borrowed shallow`: `length`, `Dict.size`,
       `Dict.keyIndex`; not `Dict.copy`, whose copy holds the values); or `p`'s own argument of a direct
       call of the declaration itself (the loop's next step). No other call of a `taken` row on
       `p`, no alias, no pattern, no answer, no store, no other call.
    4. Where the body calls itself, a run calls itself at most once (a `case`'s arms count apart; a call
       in a lambda or a local function, or a mention of the declaration as a value, counts as many), and
       the position moves one way: the index is a parameter `i`, or `o + i`, `i + o`, `o - i` or `i - o`
       of two parameters, and each call of itself passes `i + 1` or `i - 1` for `i` and `o` as it is,
       every call moving the index the same way. An index that names no parameter (a literal) beside a
       call of itself names one position in every run, and fails. The steps are exact while every `Int` is
       true of its type (`|x| ≤ 2⁵³−1`, `language.md` §13.2). With one parameter the index visits a
       position of the list at most once even past that: a double's `i + 1` is never below `i`, and a
       row answers no cell outside the list (item 1). With two, a run whose moving parameter left the
       range keeps it (`i + 1` is `i` past 2⁵³) while `o + i` can stay inside the list, and takes that
       position twice. A checked build stops that `i + 1` (`language.md` §13.3). **No build checks it
       yet** (§13.1; #1988): until it does, a program that makes an `Int` past the range can get a wrong
       answer here, as it already gets one from `i + 1 == i`. A `--release` run in which the check would
       fire is the price `language.md` §13.7 states.

    Then each run of the declaration takes a position that no other run of it takes, and the frame reads
    the list's cells through nothing but the row and the next step: the paragraph above holds. A call that
    fails any of the four is judged as a read of any other element is: the whole run, the list's own
    atoms with it, so a write of the element is a write of the list's cells, and every other holder of
    them reads it. Where the list is a root that holds each cell once (`holdsEachOnce`) at a location that
    names one value, and the index is an integer literal from 0 to 254, the list's own atoms of the run
    are read at that position of a match of the list (`Atom.pos`, as a list pattern's parts are, §4.4;
    one match for each list value, and none after a list pattern's rest was bound with no match, since
    that rest is its list's value at another offset): takes at two literal positions are two cells
    (`t1 = takeAt b 0`, `t2 = takeAt b 1`, through an alias `c = b` too), while two takes at one
    position, or any other read of the list, read the cell. Each loop of `core/` that calls a
    `traverseAt` meets the obligation, so no verdict of `core/` changes. A failed call is no refusal of
    its own, only the pessimistic side: a program is refused where a write meets a read of the cell,
    with that test's diagnostic (`run/TakenObligation`,
    `run/TakenObligationBroken`, `build/bad/TakenTwice`). *Before, no rule read the obligation and the
    list's own atoms were left out at every call, so each shape above was accepted and answered wrong in
    place.*

    *Amended 2026-12-28 (#3285).* `List.map2` to `map5` hand their function the element at one
    position of each list, as `map` does, and now read it with `traverseAt`, one call for each list,
    each meeting the obligation. Before, they read it with `at`, whose `elementof` states no position
    (§4.4), so each location of their answer that holds an element was `twice`, and a write of a pair's
    element was refused `element` though no other pair held it (`run/Map2PositionsApart`; its live
    twin, whose list is read after the write, `run/Map2PositionsApartLive`; a list paired with itself,
    whose pairs hold one cell twice and stay refused, `run/Map2SameListLive`).

    **A position** (research report 159, #2563). `List.get l i` … `List.set l i v` replaces the
    element that the `get` read, and no word said so: `set : written returned List a, borrowed Int,
    stored a → List a` is as true of `insertAt`, which keeps it, and no rule reads `set` by its name
    (rule 11). The word **`position`** on parameter `q` says that `q` names one position of the list
    that parameter 0 is: the element that `elementof` answers is the one at that position
    (`unsafeGet : borrowed List a, borrowed position Int → elementof a`), and where parameter 0 is
    `written returned` beside a `stored` parameter, the stored value goes into that position in
    place of the element there, and the result's other elements are parameter 0's at the other
    positions (`set : written returned List a, borrowed position Int, stored a → List a`). Only the checker
    reads it: it is kept in a column of its own (`Ast.OwnWord3`, `Bir.ownSlotsWalk`), beside the
    signature's other words, which stay in v1's or v2's column, so v1 and v2 read the row as before while they ran (both deleted 2026-12-22).
    Lowering accepts it on one parameter after the first, a value, in a signature whose parameter 0
    the words read so (`own_position_word`). The row marks each source of parameter 0 at or below
    its element location (`Src.p`; the dump writes `π1@1[π2]` at the position and `π1@1[≠π2]` at the
    others), unless the row casts, places a location at any place, or is pessimistic
    (`Check.wordedContract`).

    A caller reads such a source at the positions of a **match**, as a list pattern's parts
    (§4.4): one match for each list and index local of the frame (`Frame.posKey`), whose position
    0 is the element at the index and position 1 the others. The list is a part of a root that
    holds each cell once (a parameter, or a `linear` root the frame made with no `twice` entry,
    `holdsEachOnce`), at a location that names one value (no element step or deep level on the
    way), read at the position of a list pattern it was read at, if any (a spread is a view of
    other indices than its list's); the index is a local this frame bound, and a frame binds a
    local once. So two calls of one match name one array at one index, and that array is the
    same between them: a write of it in place is accepted only where nothing reads it after
    (§5, test 4), and the second call reads it; a callee that writes it and answers it gives the
    answer a new root, and so a new match. Two facts then hold. The element at the index is one
    cell and the elements at the other positions are others, since the list holds each cell
    once, so atoms at the two positions are apart (`posApart`). And the cells that `set` answers
    at the other positions do not include the element it replaced. A walked body publishes the
    mark where the list is one of its parameters, whole, and the index the local that another
    parameter's pattern binds (`Frame.posSrc`): `List.get`'s answer is `#Just.0 π1@1[π2]`, and its
    caller reads it at a match of its own arguments.

    The apart-arguments rule (§4.4) at such a call: the stored value can hold parts of the element
    that the call replaces (`{ Record.copy c | occ = 5 }` holds `c`'s `coord`), which the list holds
    at the index, so the arguments are not apart. But the callee's claims about its result do not
    rest on that element, which is in no part of the result. So where a contract holds a parameter
    in its result and in its supplies only at its storage and at its elements at the other
    positions (`Frame.positionedParam`), the argument's elements are read at the other positions
    of its match when the arguments are tested (`argsApartAt`).

    What it does not cover. `focus` (`List.update`) needs no position: its `taken` element and its
    callback's stored answer are alternatives already (`alternatives`). A read of a list by such a
    callee is a flag of the whole location, not of positions, so an element written in place
    between the `get` and the `set` is still read by the `set`, and refused. An index computed
    again (`i + 0`), or bound again to another local (`k = i`), names no match. A `Dict` has no
    such row: its `get` and `insert` are walked bodies over a tree, and `insert` writes nothing in
    place, so no `written returned` row describes it. *Before, Sternhalma's `setOccupant` answered
    its board's `coord` records `twice`, and a fold of it was refused (#2532 item 4).*

    **A position that crosses a call** (*amended 2027-01-01, #3085*). A `get` and an `insert` at
    one key are read at one match in one frame (§12 item 4); with one of them in a helper they
    were not. `store bank key acct = { bank | accounts = Dict.insert bank.accounts key acct }`
    published no position, since its list is a field of its parameter and not the parameter, and
    a helper read every value it answered at the call, so a value at the key, written between the
    caller's `get` and the call, was read by the call though the helper only moves it. Three facts
    extend the rule one call; each is the rule above, read at the caller.
    - **The list may be a part of a parameter that fields name.** A walked body publishes the mark
      where the list is a parameter or its part at field steps only, of a rank a label keeps whole
      (`Frame.fieldsOnly`): no element step, no row, no recursive place's label. The mark keeps
      `Src.p`'s form, and which list it names follows from the source's location: the list is at
      the fields above the location's first element label (`posListLoc`), the one list the body's
      own match named. A caller reads the source at its match of that part of its argument
      (`posList`, `posListAt`, then `posKey`, whose conditions are unchanged): `find bank name`,
      which answers `Ok a` of `Dict.get bank.accounts name`, is read at the caller's match of
      `bank.accounts` and `name`, through `?` as through a `case`.
    - **A parameter's cells answered at a published position are not read at the call.** The
      location gets `flag_a` and no `flag_r` from the answer (`Contract.flag_v` marks the answer's
      atoms in the frame, `Frame.finish`), as a record's field slot does (§11): the caller holds
      the answer and reads those cells where it reads the answer, at its own match. A location the
      body reads in another way (`List.length`, `Dict.values`, any row that is not `shallow`), or
      answers at no published position, is read at the call as before. A caller whose match
      fails — the index is no local it bound, the list no part of a root that holds each cell once
      — reads the answer's atoms at no position, the pessimistic side.
    - **The apart-arguments rule at such a call** (`positionedParam`, `argsApartAt`) reads a
      record's list at the other positions of its match, and the record's other parts (the list's
      storage, the fields beside it, what they hold) at no position. The contract must hold the
      parameter below the list's element only at the other positions of one parameter, and one
      list. So two deposits in a row, each a `get` and a helper's `insert`, answer each account
      once.

    Why it holds: the callee's mark says what its own walk derived, at a match that its own
    parameter and index local named; the caller's match names one array at one index between the
    calls by the same argument as above (the frame binds the local once, and the list is a part of
    a root that holds each cell once); and a cell not read at the call is read where the answer is,
    which is no earlier than the call. A key that is another expression (`acct.owner`), another
    key local, or a helper that reads the values stays refused (`run/DictKeyAcrossCall`, its live
    twin `run/DictKeyAcrossCallLive`).

    The words were shared while three checkers ran: a signature with a word that only v2 and this checker read was kept in a column of its
    own, which v2 and this checker read and v1 did not; any other signature was in v1's column, which all three
    read (`Lower.recordOwnWords`, `Bir.ownSlotsV2`; the columns stay). So a row was written only where its words were true
    and **v1 and v2 read them as before**: v1 was frozen, and v2 judged the same programs in the gates. A true row that failed this was
    not written, and the function stayed walked or unknown code — the pessimistic side. `Dict.focus` was
    one (report 117 §10): `taken` names an element of a list, and v2's reader of rows knew no other
    value to take, so a row there changed v2's verdicts. *Amended 2026-12-23: v1 and v2 are deleted (2026-12-22).*

    **A platform's trusted row** (the owner's decision of 2026-11-15, #2508; built on `Hosted`'s own
    body by research report 154, #2552). A row may stand on a walked body that runs code the checker
    cannot follow, where a fact of that body says what the code is. One does: `Hosted.compare : borrowed
    Key, borrowed Key → Order` (`platforms/browser-base`). Its body runs a comparer (`Js.apply`), which no
    rule follows. It reads that comparer from a `Map` private to `Hosted`, keyed by a type identity, never
    from a key (`boundary.md` §9.8.3, amended 2026-11-17), and `Hosted.key` is the map's only writer: it
    stores `comparer k`, a call of the key type's own `compare`, which `key`'s `where k.compare` hands as
    evidence and which is judged there (rule 11): a `compare` that writes or keeps a parameter is refused
    where `key` is called, in whatever package calls it. A refusal of evidence stops the build of core and
    of every platform, a project's own layer included, as it stops the program's, though their writes are
    not enforced: evidence can be kept and run later on another package's values, as `key` keeps it
    (`Enforce.checkModule`; `browser/tea/KeyLayerKeeps`, a layer that made a key of its own type whose
    `compare` kept its list, which the first review of research report 154 found accepted and trapping). The deleted checker v1 read the same words and did the same: a function handed as evidence that wrote or kept a parameter was a pending line in every package (`Ownership.evidence_detail`), and `Enforce.checkModule` stopped the build of core and every platform on it (a v1 line of the same kind as this checker's; `KeyLayerKeeps`'s `.sanitize-lists-refuses`).
    So every comparer `compare` can run reads its two keys and keeps nothing, and `compare` borrows both;
    an identity with no comparer stops the program. The fact is one of `Hosted`'s code (and of the host's
    `Map`, whose methods a platform could change for every module at once, as it could change the
    built-ins that every sibling of core calls), so it holds whatever a `Key` value is: research report 153 §4 found a `Key` made with `Js.to`
    whose comparer kept its key (`browser/tea/KeyForgedKeeps`), and a real key whose comparer property a
    platform overwrites (`browser/tea/KeyAltered`) is the same; neither comparer runs now. (The owner
    asked for every `Key` to come from `Hosted.key`; that alone would not close the second program, which
    alters a real key.) What a forged key still has is `Js.to`'s general hazard, which every type has: a
    value whose reads run a getter or a proxy's trap, the platform's duty (`boundary.md` §4.2). The words
    were v1's too, and v1 read them (v1 is deleted). The test is `browser/tea/KeyCompareKept`: a key type whose `compare`
    writes its key is refused where `Cmd.keyed` hands it to `Hosted.key`. The platforms write nothing in
    place of their own, so the row wins verdicts of `Tea`'s tables (`tableInsert`, `tableRemove`,
    `tableGet`, `tableLower`, `tableMember`), not stores.
    *Amended 2026-12-25 (*A worded body of a platform does not reach JavaScript*, below):* the row's
    body reached JavaScript, so it is a `foreign` again, as it was until 2026-10-26: `pub foreign
    pure compare : borrowed Key, borrowed Key → Order`, whose sibling answers `"LT"`, `"EQ"` or
    `"GT"` (`Order`'s tags, which every build keeps because a `foreign` names the type) or what the
    comparer answered. The `Map` of comparers is the sibling's, and `foreign pure register`, which
    `key` calls, is its only writer. The fact above is unchanged: it is now a fact of `Hosted.js`,
    read from the `foreign`'s words. A beni body over a `foreign` handed the three orders, which
    names no `Order` in a `foreign`, was measured too: its wrapper made each release page that keys
    a command 39 to 41 bytes larger, against 6 to 39 for the `foreign`.

    A row of JavaScript is true only of what the operation can run. A property read (`Js.get`) runs a
    getter or a proxy's trap with the object as receiver, and turns an object name into a key with its
    `toString`; a comparison (`Js.lt`, `gt`, `le`, `ge`) runs an object operand's `valueOf`. Each can
    keep what it is handed, so each operand has no word and escapes: `Js.get` is unknown code, and the
    comparisons are `a, a → fresh bool`. `unused` is true only of an operation that coerces nothing
    and whose answer no write in place changes (`isNull`, `typeIs`, `fingerprint`). `Js.same` coerces
    nothing but is `borrowed a, borrowed a → fresh bool`: an in-place write keeps its base's object, so
    a value kept from before the write is `===` to the written list, which it is not where the write
    copies. An identity compare reads its operands (research report 140).

    **The words are trusted** (*amended 2026-12-24, the owner's decision: "I think the words should
    be trusted."*). A platform's worded declaration (core's too) whose beni body reaches JavaScript
    (below) is trusted by its words, as a `foreign` row is. Its author follows one rule: **the words
    are true of the whole body, JavaScript included**. That covers what the body and the JavaScript
    it calls do with each parameter and with the values reached through it (reads, writes, what
    stays in storage), what the result holds, what the body hands its function parameters and how
    often it runs them. False words there are the platform author's defect, not a hole in the
    checker. The comparisons of this rule and of §7 (`Check.falseWord`, `Check.ownWord`,
    `Check.untrustedWrites`) stay: they refuse false words where they find them, but they are an
    aid, not the guarantee. A path that they do not follow is not a soundness hole; where the text
    below or in §7 says that something is not compared, it states a limit of the aid (#3135, #3147,
    #3149 to #3158). A body that reaches no JavaScript is still compared as below. Two gaps of the
    comparison also reached such a body, `once` and the answer of a worded callee that hands a
    parameter to unseen code (#3160); both are closed (*amended 2026-12-24*, below: *a function
    parameter's use*, and *A worded row whose own body reaches no JavaScript*).

    **The words are trusted, whatever the body reaches** (*amended 2026-12-25, the owner's decision:
    "Yes. Trust."*). The decision above covers every ownership word that a **platform** writes, also
    on a beni body that reaches no JavaScript. The author's rule is the same: **the words must be
    true of the whole body**, and false words there are the platform author's defect, not a hole in
    the checker. The comparisons still run on such a body and still refuse the false words they find
    (`false_ownership_word`), but as an aid: a path they do not follow is not a soundness hole. Two
    examples are the row's `taken` claim that the element is apart from every other position of the
    list (`taken`'s `free`, below; blind round MA's F1) and a count of positions that the words state
    (*What it does not judge*, below; MA's F2, #2575). Where the text below says that the walk sees
    all of such a body, it says what the comparison can see, not what the checker guarantees of a
    platform's words.

    **A worded body of a platform does not reach JavaScript** (*amended 2026-12-25, the owner's
    reserve rule*, #3184). Outside core, a declaration with an ownership word whose beni body reaches
    JavaScript (`Check.reachesJs`, below) is refused, `worded_body_calls_javascript` at its name, in
    the build of every program that loads its package, wherever its lines are enforced. The message
    names the callee through which the body reaches JavaScript (`Mod.js_via`: the first edge that
    counts, or the wordless declaration of the module through which it reaches it), or says that the
    edge is code the checker cannot see, which `reachesJs` reads as JavaScript (`Mod.js_unseen`: a row
    with no contract, one that casts or hands a parameter to such code, a codec), and says to write
    the declaration as a `foreign` with a sibling function, whose words are trusted (*The words are
    trusted*), or to drop its words. A refused body is not compared with its words (`Check.ownWord`
    does not run on it). So a platform's worded declaration is a `foreign`, whose words describe
    JavaScript that no walk reads, or a beni body that reaches no JavaScript, which its walk sees
    whole and is compared with (*A worded body is checked against its walk*); no platform body mixes
    the two. A worded callee is read by its words and does not carry the bit (below), so a body that
    reaches JavaScript only through a worded row of its module that does is not refused on that
    ground: that row is refused itself, and once it is a `foreign` its words are trusted.

    **An `entry` row is not refused for it** (the same amendment). A row whose one word is `entry`
    on its record, read as the runtime's protocol (`Contract.entry`; rule 13), states no fact of its
    body: the record is not compared (*an `entry` row*, below), and what the runtime does with it is
    judged at the program's entry, by the protocol, whatever code reaches the runtime, a sibling or a
    beni body over `Js` alike (`Check.entryOnly`). Writing such a row as a `foreign` would trust the
    same protocol and check nothing more. A row with `entry` and any other word, on another
    parameter or on its result, is refused as any, and so is a row of more than one parameter: only a
    row of one is called through the protocol (`Frame.entryCall`), and at a row of more the record was
    read as a parameter its words describe, which no walk checked (`build/bad/WordedEntryRowJs`, which
    printed a wrong answer before). That judgement is made only at a call that names the row: called
    through a function value (`apply Ep.keep`, `List.map … Ep.keep`), the caller reads the row's
    contract. *Amended 2026-12-25* (#3190): in that contract the record escapes (rule 13, *A call
    the protocol does not judge*). Before, it said nothing of the record, and what the record's
    functions captured did not escape, for a `foreign` entry row too.
    The shipped entry rows whose bodies reach
    JavaScript are `browser`'s `Browser.program` and `Browser.hosted`, `browser-tea`'s
    `Tea.element` and `Tea.application`, and `browser-inline`'s `Tea.sandbox`, `element`, `document`
    and `application`, whose bodies the `inline` lowering never reaches (*Amended 2026-12-25*: this
    reading is the lane's, recorded for the owner, #3186; the alternative is a sibling for each
    of the eight, which `browser-inline.md` §10.5 retired on 2026-10-29 for its development bytes,
    and for `browser-tea`'s two a rewrite of its runtime in JavaScript).

    **The shipped rows of that shape** (2026-12-25): `browser-base`'s `Hosted.compare` is a
    `foreign` again (*A platform's trusted row*, above); `node`'s `Ssr.render`
    is a `foreign` again, `borrowed`, as it was until 2026-10-26 (`Ssr.js`); and `Node.print`,
    `Node.printLines` and `Node.exitWith` lost their words (`fresh` on a `Program`, and `borrowed`
    on `printLines`'s list): their walks answer a `Program` that may hold `outside`, which no write
    can reach, and `printLines` reads its list's length with `List.length`, so it keeps none of it.

    This closes by construction the family in which the JavaScript of a mixed body kept, past the
    words, a loan that its words call `borrowed` or `cellread`: a lambda, a local function or a
    wordless helper of the body hands a `foreign` with no words a function that captured the loan
    (#3178, #3183, #3184). Six rounds of review of #3179 each found a new route, because "JavaScript
    keeps this function past its words" is a fact of no whole contract, and the readings below
    follow routes one at a time. The owner took this rule in advance for that case. Since this
    amendment, *What a worded body that reaches JavaScript does itself* and its amendments (#3135,
    #3142, #3148, #3164 on the paths that reach JavaScript, #3174, #3176, #3178 with #3179), and the
    refusal of §7's *A worded body is not trusted for a write* (`Check.untrustedWrites`), serve
    **core only**: no platform body reaches them, and their fixtures on test platforms are refused
    with this code.

    **How core's mixed bodies are judged.** A worded row of `core/` whose body reaches JavaScript
    keeps that body (40 rows on 2026-12-25: `Debug.log`, `Debug.toString`; `Deferred.make`, `wait`,
    `complete`, `poll`, `isDone`; `List.cons`, `append`, `set`, `push`, `pop`, `copy`, `sliceOf`,
    `insertAt`, `removeAt`, `unsafeGet`, `view`, `base`, `offset`, `builder`, `done`; `Ref.make`,
    `get`, `set`; `Schema.print`, `printWith`; `String.words`, `lines`, `split`, `indexes`, `toList`,
    `fromList`, `join`; `Task.spawn`, `spawnIn`, `join`, `spawnDetached`, `raceOk`, `timeout`). Its
    words are trusted, as the 2026-12-24 amendment above says, and core's authors make them true of
    the whole body; its own part is compared with them (`Check.ownWord`, `false_ownership_word`); a
    write that rests on its callers' ground is refused (§7); and a wrong answer through a path that
    the comparison misses is a defect of core to fix, not a trusted mistake. No route of #3178,
    #3183 or #3184 reaches one of the 40 as they are written: the routes need a function that
    captured a loan of a `borrowed`, `cellread` or `lent` value, handed to JavaScript that keeps it
    past the row. The `List` and `String` rows hand `Js.pure` and `Js.each` no function that
    JavaScript keeps; `Ref`'s, `Debug`'s and `Schema`'s run no function they are handed past the
    call; `Deferred.wait` keeps only `Task`'s own `resume` (`Js.from resume`), which captured no
    loan, and `complete` stores its `consumed cellstored` value; `Task.spawn`, `spawnIn` and
    `spawnDetached` keep functions their words call `escaped`; `Task.join` keeps `joined`, a
    top-level function; and `Task.raceOk` and `Task.timeout` keep their thunks only in fibers of a
    scope (`within`) that ends before they answer, the timer's lambda capturing a `Duration`, which
    holds no cell. A new mixed row of core, or a change to one of these, is read the same way.

    Two things do not change. **Core is checked** (§7): core's words are not trusted on the ground of
    this amendment, so for a body of core that reaches no JavaScript a word the walk can disprove is
    a refusal, and a wrong answer through a path the comparison misses is a defect to fix (core's
    bodies that reach JavaScript stay as the 2026-12-24 amendment above says). And in a body that
    reaches no JavaScript (and an alias compared with what it names), **true words must give true
    answers**: where no word can say a fact that a caller has to act on (a write of what a function
    parameter or a held function answers, #3161; the facts of a held function; the fiber facts), the
    refusal of the body below is part of the guarantee, since its author has no true words to write.
    A refusal of a line that a caller's words cannot judge (§7, *A worded body is not trusted for a
    write*) stays for every body.

    **A worded body is checked against its walk** (research report 162, #2573). A row is trusted
    because the checker cannot see what its JavaScript does. A worded declaration with a beni body
    is walked all the same (§7), and where its body **reaches no JavaScript** the walk sees all of
    it: its contract is a fact of the body, and a word that claims less than it is a mistake of the
    platform's author that the build can see (`peekBody : borrowed shallow Dict Int (List Int) →
    Int` whose body reads `Dict.get d 1`'s length: a caller wrote that list in place, then called
    it). So the walk's contract must be **below** the words' (`Check.falseWord`): every fact a
    caller reads of the walk, the words say too, or something more pessimistic. Words that claim
    more than the walk found (a conservative word) are allowed. Where the walk's contract is not
    below the words', the declaration is refused, `false_ownership_word` at its name, in the build
    of every program that loads the package that declares it, wherever its lines are enforced
    (`--ownership-everywhere` or a chain that writes in place), naming the
    declaration, the parameter or the result, and the word. It is a refusal, not a panic: the
    mistake is the platform's, and every build makes it. The check runs when the module's walks and
    budgets are done, and counts no work: no limit and no other verdict depends on it.

    A declaration **reaches JavaScript** (`Check.reachesJs`) when one of its edges
    (`Edges.declEdgesAt`: the values its instructions and local functions name, its dispatch
    terms) is

    - a declaration of core's `Js`, a `foreign` with no words, a markup primitive or a name with no
      definition, named where the type it is read at holds a cell (`Check.touchesCells`: a
      parameter, a function parameter or the result of that type has a location, or the value's own
      type has one; `Js.shiftRightZero` on two `Int`s, as `List`'s bounds test calls it, sees none);
    - another module's derived row with no published fact, or a codec: the compiler's code, which no
      walk reads by a body (this module's derived rows are read through the methods they call, which
      `Edges` yields as edges of their own, so `( 1, 2 ) == ( 2, 1 )` reaches nothing);
    - a worded row that hands a parameter to code no walk sees (`Check.handsUnseen`: a parameter
      with no word or `unknown` that holds a cell, a function parameter with no word, the result
      word `unknown`) and that is no beni body that reaches no JavaScript itself (*amended
      2026-12-24*, #3160; *A worded row whose own body reaches no JavaScript*, below), or whose
      contract casts;
    - a declaration with no words that has no contract (its walk gave up, or its module passed a
      limit), whose contract casts, or whose own body reaches JavaScript, in this module or another
      (`Published.js`; a module of an application has no words and publishes none, so each of its
      declarations reads as one that does).

    **An edge counts only where what it can see reaches the contract** (research report 164,
    #2577). Each of the edges above is read where it is, by the walk's own values:

    - an edge that is the callee of a call or a method call that the walk applied, in a frame that
      it finished (`Frame.noteJsSite`, `Frame.judgeJsSites`), counts where a value handed to the
      call — an argument, the receiver, a closure's captures, at any depth of the runs of the roots
      that hold them — can hold a location of a parameter, a capture or a function parameter's
      answer (a part of a parameter with no location holds none: `round x` on a `Float` sees no
      cell); where a root that the call was handed or answered is one the frame's answer can hold
      (what the answer is made from); or where the call made the frame cast (`casts`, which the
      walk does not trace by value). Every walk of the instruction counts: one that counts is
      enough;
    - any other edge — a function value handed on (`List.map xs String.fromInt`), a dispatch site
      that is no call, an instruction that no finished frame applied — counts where the type it is
      read at holds a cell (`touchesCells`), whatever kind of callee it names, and is then read by
      its kind as above;
    - an edge that answers a function, at its result or inside it (`Check.answersFn`), counts
      whatever it was handed and whatever its type holds (*amended 2026-12-25*, the fourth review of
      #3188): the function is code that the callee made, the body may call it with its own values,
      and that call names no declaration, so it is no edge itself. `k = later ⊤` then
      `k (λ⊤ → List.length xs)` with `later : ⊤ → ((⊤ → Int) → Int)` a `foreign` with no words
      counts at `later` (`build/bad/WordedBodyCallsJs`'s `viaLater`); before, neither the site,
      handed only `⊤`, nor the type, which holds no location, counted, and only the comparison
      with the words refused such a row. A method call is read by its own type, its answer
      (`h.getK`, `viaMethod`; the fifth review); a `type_dispatch` site as a reference;
    - a row of the reference table (`Edges`' first leg, at no instruction) names a reference that
      an instruction of the declaration holds, and is read there; a row whose name no instruction
      of the declaration holds counts.

    The values are read as they are, with no step (`Frame.siteHolds` reads the nodes, the roots
    and their runs, never `leaves` or `reach`, which count work), so the reading counts no work:
    no limit and no verdict depends on it. So `peek d = if round 1.5 == 2 then List.length
    (Maybe.withDefault (Dict.get d 1) []) else 0` reaches nothing: `round`, a wordless body over
    `Js.call`, is handed a `Float` and answers an `Int`. `Js.same [ 1 ] [ 1 ]` is handed two new
    lists that the answer does not hold, and reaches nothing; `Js.same [ d ] [ d ]` is handed a
    list that holds `d`, and a wordless helper that hands its parameter to `Js.same` reaches
    JavaScript for a caller that hands it `d`, not for one that hands it `[ 1 ]`. *Before, each
    edge to such a callee counted whatever it was handed: one call of `round`, `toFloat`, `//`,
    `String.fromInt`, a string `++`, `Debug.toString` or `Js.same` turned the check off, and a lying
    body was trusted (blind round AO; `run/WordedBodyFalse`'s `peekRound` and its twins).*

    A worded callee is read by its words, which are its contract, and its own body is checked where
    it is declared: it does not carry the bit to its callers. A body that reaches JavaScript is not
    checked whole (amended 2026-12-24: its own part is, below): the walk reads JavaScript by its rows, which are pessimistic where they see a cell
    (`Js.call` lets each operand escape, `Js.to` casts), so the walk finds more than the body does.
    JavaScript that sees no cell the contract describes makes nothing of the contract pessimistic
    but the cells it is handed and answers, and those the answer does not hold: the walk's contract
    of the rest of the body is the body's. (A value it answers that the body hands a function
    parameter is read as the row says, `outside` where it says so: a refusal at most, never an
    acceptance.)
    **What a worded body that reaches JavaScript does itself** (*amended 2026-12-24, #3135*). Such a
    body is checked too: against the part of its walk that is its own (`Frame.ownContract`,
    `Check.ownWord`), as a body that reaches no JavaScript is checked against all of its walk. A
    fact that reached the body through no call of a callee that JavaScript can run past its words is
    the body's own, and it is compared with the words. A fact that came through such a call is taken
    on that callee's words, as before. The walk keeps the provenance of its facts (`Frame.own_track`)
    in each module whose bodies are read for JavaScript and that has a worded declaration, for each
    declaration with a parameter that is worded or that a worded body of the module names, at any
    depth (`Check.ownDecls`, one pass over their instructions), and for each lambda and local
    function of one; no other walk pays for it:

    - a **call of such a callee** (`Frame.jsSite`, `Mod.jsCallee`) is a call of a declaration of
      `Js`, a `foreign` with no words, a markup primitive, unknown code (a name with no definition,
      a function parameter's or a held function's value that is none of the body's own, a top-level
      value named as the callee that is such a callee, has no contract, or that JavaScript made: of
      the module, its body is a call of a row of `Js` that runs no lambda or of JavaScript with no
      words (`isPlain v` with `isPlain = Js.to …`; not `Js.pure λ⊤ → λl → l`, nor a worded row
      that hands its function on); of
      another, its body reaches JavaScript (`Frame.topJsFn`, `Mod.topMadeByJs`)), a worded
      row that hands a parameter to code no walk sees (`handsUnseen`) or whose contract casts, a
      declaration with no contract or whose contract casts, or a wordless declaration of another
      module that reaches JavaScript (`Published.js`: its own part is not published). Every fact the
      walk notes inside the call is that callee's: a read, an escape, a write, a cast, a use of a
      function parameter, and the mention of a function handed to it, or answered by it, as a value
      (`mention`). What it answers, where the call made it, each root the call made, each part read
      of those (`project`), and a value of `Js` or of a `foreign` with no words read by name
      (`Js.null`) are JavaScript's (`js_vals`, `js_roots`). The words of the callee (`Js.ref`'s
      `escaped`, `Js.from`'s) are not compared with the body's, so a body that keeps its parameter
      in a `Js.Ref` is trusted, as before: taken as the body's own, those words refused nine rows of
      `core/` (`List.push`, `List.set` and seven more), which hand `Js` their parameters to edit
      them in place (#3149); a value every reader shares answered
      there is a new value of no cell, so that it can be told apart. A value that was there before
      the call, an identity's argument, is not: `Js.to (Js.from xs)` answers `xs`. A field read
      straight off such a cast (`(Js.to (Js.from r)).a`) is read as a part of a value of `Js`, and
      is trusted (#3149);
    - a **call of a body of the module's own** (a wordless declaration of this module, a lambda, a
      local function) whose own walk reached such a call is read by its contract, and the part of
      its walk that is its own (`Mod.own_walks`, `Mod.code_own`; `JsCall.own`) is the body's
      (`endJsSite`): its escapes, writes and reads of each argument and capture, the arguments and
      the `outside` that its answer and its renewals hold (`echoes`), and what it does with a
      function parameter of the body that it is handed. A renewal of a capture is kept on the root
      the capture stands for. Where it answers or renews with what a function the body handed it
      answers (`app (λ⊤ → xs) ys`), an argument or a capture, that is the answer of the body's
      function parameter where it is one, or else what the function's own part answers of its
      captures, of `outside`, and of what the callee hands it. A function it does not know (a
      top-level function, a lambda of another module), or a source no echo follows (a function's
      answer handed on), answers each value the call has, the function whole, and `outside`
      (`Frame.fnAnswerEchoes`, `allEchoes`). What the callee hands a function parameter of the body
      that is another function's answer, or a held function's, is each value the call has; a held
      function's answer is each value the call has too. A function the body made (a lambda, a
      local function, a partial application) that the own part runs is read as a call of it: what
      its own part does with its captures, and with what the own part hands it, is the body's. Each
      such function, with what it is handed, is read once in the reading of a call, so the reading
      stays linear. An own part that loses the function lets each value it captured escape; one
      that lets the function's answer escape lets what it answers escape. What the own part hands it
      from outside every frame is `outside`, and what it hands it from another function's answer is
      the one value that answer is whole, or nothing where the answer is new; both only where the
      function reaches no JavaScript itself; a value of the body that may hold `outside` as its own
      (a top-level value read, or a join with one) is handed as one only there too. What the own
      part hands it is read entry by entry (`Fn.off`): a parameter of more than one entry is handed
      the values its entries are parts of, as one of them (more than each entry holds), and spills
      where an entry is anything but new or a part of a value the own part has. Whether a value
      holds `outside` is read once while no new echo comes. Where the own part hands it anything else (a held function's answer, an answer that is
      `outside`, a part of a value or two values, two values at one parameter),
      or the reading is 32 functions deep, each value it captured escapes, and so does each value
      the call has. A join of functions (an `if` or a `case` whose arms are functions) is each of its
      arms, each read once, here, in what such a function answers, and in a row of `Js` that runs a
      lambda. A renewal inside a lambda that
      `Js.pure` runs, from a captured function's answer, is not compared (#3154). Each echo is kept at the location of the
      answer it is at and of the argument it names, where the argument is at the parameter's type;
      an argument at a type variable or at `Js.Value`, whose one location holds a value whole, is
      named whole, and is read at a location of the body's answer as the value it is there, when it
      is of that answer's type (`Echo`, `ownValAt`). So `idPeek xs = _ = peek xs; xs` answers `xs`
      in a worded caller that answers `idPeek xs`, and `List.push`'s `Js.to a`, with `a` its
      `editable (Js.from xs)`, answers `xs` at its storage and its elements at its elements;
    - a **function of the body's own** (a lambda, a local function) whose own walk reached such a
      call, and which the body hands to another callee, is judged there by its contract as before,
      but what its contract adds to its own part is JavaScript's, as in a call of it, and what its
      own part does with what it captured is the body's (`Frame.judge`): `List.map xs λx → _ =
      peek ys; x + 1` lets no `ys` escape;
    - any other row of `Js` that runs a lambda it is handed (`Js.each`) is read in the same way,
      but for what the lambda answers: what each lambda does itself is the body's;
    - a call of `Js.pure`, `Js.suspending`, `Js.finally` or `Js.catchIf` is such a call, and its
      words say all that it does with the lambdas it is handed: it runs each with nothing or with
      what JavaScript threw, and answers the first one's answer, or `catchIf`'s third's
      (`Js.pure λ⊤ → …` is its body). So what each lambda does itself is the body's, as in a call of
      the lambda (`Frame.runnerEcho`, `Mod.jsRunner`): `Js.pure λ⊤ → xs` answers `xs`. Handed a
      function that is no lambda (`Js.pure thunk`), it is no such call: it is the body's own, read
      by its words, which run that function;
    - every other call is the body's own, read by its contract, as in a body that reaches no
      JavaScript: a worded row whose words say all that it does (`Ref.set` keeps its value; its own
      body is checked where it is declared), a wordless body that reaches none, and any other function whose code the walk does not know: one the body read back from
      where it put it (`g = Ref.get r; g xs`), one a call answered (`g = pickJ ys; g xs`, even where
      `pickJ` reaches JavaScript), a top-level value whose walk answers lambdas (`idTop = pick 0`)
      or reads one out of a value every reader shares (`idMaybe = Maybe.withDefault fm ident`),
      named or reached by dispatch. That is unknown code of the body's own: its call is read on the
      pessimistic side (`flowTop`).

    The body's own contract is the walk's contract with each fact that the body made outside every
    such call, of values that came through none: a source of the result at a location where a value
    of the body's own holds it there (`ownValKeysAt`, as `finish` reads the result; a value made of
    such an answer by its echoes there, as above); a source of a renewal, or of what a function parameter is handed,
    where a value of the body's own holds it; a parameter location's escape, write, read or answer
    where the body's own escapes, writes, reads, answers and renewals reach it; a function
    parameter's `called`, `lost`, `rewrites`, `free` and answer's escape where the body's own use
    made them; a cast and an old answer where the body's own value is. `outside` is the body's own
    only where the body itself read a top-level value that can hold a cell (an object of
    JavaScript's, a `Js.Value`, holds none: what a cast makes of it is the caster's, as for every use
    of `Js`, where that value's walk answers no value outside every frame: `sentinel = Js.from
    { waiting = True }`, not `Js.from shared`; a top-level value is evaluated once, so what
    `sentinel` holds is shared, and a body that answers `Js.to sentinel` under `fresh` is trusted as
    an answer of `Js` is, #3149), or applied a contract of its own that names one
    (`own_outside`): no atom says which
    value outside every frame it is, and JavaScript's values are such values too. A position the
    words state of a parameter's list (`Src.p`) where the body's own part answers the list's elements
    at every position is asserted, not judged (`srcCovered`'s `asserted`): `List.set` answers its
    list whole where the index is outside it, which no walk tells apart from an index inside it
    (#3147). Every fact it keeps is a fact of the walk's, so it is
    below the walk's contract. It is compared with the words by `falseWord`, and a mistake is
    `false_ownership_word`, as above. The reading counts no work (`Mod.quiet`): no limit and no
    verdict depends on it, and it reads each node, root and atom of the frame once for each set of
    keys (the result at each of its locations, the reads, the escapes, the writes, the renewals,
    and the hands of each function parameter).

    *Amended 2026-12-25 (#3174): the points inside the call where code of the caller runs.* The
    own part keeps a mark of a cell's handle (`flag_m`, §13 item 12) only where the body's own
    facts make it (`Frame.own_marks`), and the sources of a moment (§13 item 11) only where the
    body's own values hold them (`Frame.ownMoments`); it is then compared at those points as a
    whole walk is (*Below*, *the points inside the call where code of the caller runs*,
    `Check.falseSwitch`). A probe's mark (item 12, *The probe*) is the body's where an operand of a
    switch point that is no call of such a callee (a call of a function of the body's own that kept a
    part of its own, `JsCall.own`, is the body's: `f l0` with `f = λxs → (Io.sleep 20; List.length
    xs + 0 * peek ys)` is refused) reaches the contents, read, for a function of the body's own
    (a lambda, a local function), by its own part (`Mod.code_own`, as `judge` reads it; so
    `Task.callback λres → (Task.resume res (peek (Ref.get r)); …)` hands JavaScript the contents
    in its function, which is JavaScript's, and marks nothing), where, at a call of such a callee, a function
    of the body's own that the call is handed keeps a value of the body's own that reaches the
    contents (what it captured, or what it answers of a handle it captured; its own sources meet
    those of the contents), unless the call is of a row of core's `Js` that cannot suspend: the
    callee runs it, and what it keeps is the body's loan (such a row runs no other fiber while it
    runs the function, as *Below* reads a body that cannot, #3175, and its words say whether it
    keeps it; a `foreign` with no words may keep it and run it after the call)
    (`Frame.opReachesOwn`; `l0 = Ref.get r; Task.scope λs → (Io.sleep 20; List.length l0)` and
    `l0 = Js.finally (λ⊤ → Ref.get r) …` kept across a sleep are refused; a version a probe makes of
    a root of the body inside such a call, `renameContents`, is that root under a new name and the
    body's, not a root the call made), where an escape the body
    made itself does, where the body stored a value in the cell (unless the switch point is such
    a call and what it stored came through one), and where a read after the switch point reads a
    value of the body's own that reaches the contents (its own sources, `ownValKeys`, meet those
    of the contents, `ownAtomKeys`; `Frame.ownUseAfter`), wherever that read is, a call of such a
    callee too. Every other mark (a callee's, applied at the call; a hole of markup) is the
    body's, on the pessimistic side. So what a call of such a callee does at its own switch point
    with what it is handed is the callee's, which its words state, and so is a value it answered
    that the body holds across a switch point: what `Task.join` holds across its switch points,
    and hands `Js.suspending`, is what `Js.from` and `Js.apply` answered, and it stays. A value of the body's own kept across a park is
    the body's loan wherever the park is, at a call of such a callee too: `l0 = Ref.get r; k =
    Task.callback …; List.length l0 + k` is refused. This is more than *keep only the marks made at
    a switch point that is no such call*, which #3174 first proposed: that rule takes the loan
    across `Task.callback` for the callee's, and no word of the callee states it. A moment on a
    handle keeps each source it holds, or that a later write writes in place, where the value of
    some tracked parameter or capture at some point where code of the caller runs holds it through
    the body's own values (more than at each, read only as the facts of the walk it keeps), and
    `outside` only where the body read one itself: `Deferred.wait`'s park names the `outside` that
    `Task.callback`, such a call, left in the cell, and the cell's own contents, which are no
    news (`Frame.parkNews`), so it stays. A moment's writes and kinds, and a park of no handle,
    stay whole. Before, the own part kept every mark and moment of the walk, so the comparison was
    not run on it, and `sleeps r ys = (l0 = Ref.get r; Io.sleep 20; List.length l0 + 0 * peek
    ys)` under `cellread` and `borrowed`, with `peek` a `foreign`, printed `4;1,2,3,9` beside a
    writer fiber where a copying build prints `3;1,2,3,9` (`run/WordedRowJsParksLoan`, twenty
    rows: each row of `run/WordedRowParksLoan` with a call of JavaScript, the kept list handed to
    JavaScript before the park or after it, a park in `Task.callback`, an answer kept across a
    sleep, the kept list handed to a lambda or a local function of the row that parks, a lambda
    run by `Task.scope` that keeps it, what `Js.finally` answered of a read of the cell, and a
    lambda that a `foreign` with no words keeps and runs after the park;
    `build/bad/WordedRowJsParksLoan`). Rows that call JavaScript, park and keep no value
    of the contents across the park stay (`run/WordedRowJsParksTrue`). `core/` and every module
    of every shipped platform check unchanged. A loan kept through a value such a call answered
    (`l0 = ident (Ref.get r)` with `ident` a `foreign` with no words, `Js.read (Js.ref (Ref.get
    r))`) is that call's answer, a new value of no cell (above, #3149): the words are trusted for
    it, as for all that the body's JavaScript does, and a sanitised build traps where they are
    false.

    *Amended 2026-12-25 (#3178): a function the body runs that hands such a callee a function.* The
    rule above reads a function of the body's own handed to such a call at the row's own switch
    points. A function the body runs inside a call of a row of core's `Js` that cannot suspend, or
    calls itself, is read by its own part (`runnerEcho`, `ownEcho`), and that part, of a lambda, a
    local function, or a wordless declaration of the module a worded body names (`Mod.code_own`,
    `Mod.own_walks`), applies the same rule, at any depth: where it hands such a callee, at a switch
    point, a function of its own, what that function keeps of what it captured is its own escape
    (each capture its own part keeps, and each other that is no cell's handle read through itself,
    at any depth of captured functions), a value that holds a function (a field or an element of
    what it captured, what a call answered: its place holds a closure, `Frame.holdsFn`) is its own
    escape whole, and a function it was handed or captured that it hands there is lost
    (`Frame.ownKeptFns`): the callee may keep the function and run it after the call. A row of
    core's `Js` that cannot suspend is no such callee here either: it runs the function within the
    call, and the function's own part is read there. A worded row's own frame does not apply it:
    there the rule above reads the function at the row's probes. Where the callee is a function the
    function captured or was handed, its frame cannot see that it is such a callee, and the caller
    that runs the function reads it: where the value at that function parameter is a top-level value
    that is such a callee, or a function whose code the walk does not know (one a call answered, one
    read out of a value), what the own part hands it at a parameter whose type holds a function is
    the caller's own escape, whole (`Frame.echoJsFnArg`, in `echoFnArg`): `k = later; Js.finally (λ⊤
    → k λ⊤ → note (List.length l0)) λ⊤ → ⊤` is refused. Where such a function hands a function whose
    call of it the function does not see (a local function of the row, a function it was handed or
    captured) a top-level value that is such a callee, or a function it was handed or captured, what
    that function may hand it at a parameter whose type holds a function is the function's own
    escape, as at a call of the callee, and it escapes in the function's walk too, for the
    function's own part is a cut of its whole contract and the whole contract has no such escape
    (`Frame.ownKeptByFn`): `run k h = k h; Js.finally (λ⊤ → run later λ⊤ → note (List.length l0)) λ⊤
    → ⊤` is refused. A function it captured is read so on the pessimistic side, for the function
    cannot see what it is; a function parameter of its own is not, for its caller reads what it is
    handed (`echoFnArg`): `apply k h = k h` stays. Where such a function hands a callee a function
    of its own, and the callee hands that function's parameter a value that may be such a callee
    (one, a part of a value built here that holds one, or a capture or a root of the function's own
    whose type holds a function, whose parts it does not see), what the function hands that
    parameter is read so too (`Frame.readJsParams`): `Maybe.map (Just later) λk → k λ⊤ → note
    (List.length l0)` and `List.map [ later ] …` are refused. Where the callee is a function it
    captured, each function parameter of that function's own that it runs is read so, on the
    pessimistic side: `open λk → k h`, with `open` a local function of the row that reads `later`
    out of a value the row built. Such a callee is also a function that keeps what it is handed for
    one: a partial application of one (`later _`), or a function of the module whose own part lets a
    parameter of its own escape or loses it, as its whole contract need not (`λf → later f`;
    `Frame.keeperFn`). And where such a function hands a callee a function of its own whose own part
    so keeps a parameter, what the callee hands that parameter is read as kept
    (`Frame.readOwnParams`): `List.map [ l0 ] λxs → later λ⊤ → note (List.length xs)` and `run λf →
    later f`, with `run k = k λ⊤ → note (List.length l0)` a local function of the row, are refused;
    where the callee is a function it captured, each value the call hands it is read so, whole,
    except a cell's handle (`app l0 λxs → later …`). Read by the body that runs the function, the
    escape is the body's own, and a word that keeps it is false: `l0 = Ref.get r; Js.finally (λ⊤ →
    later λ⊤ → note (List.length l0)) λ⊤ → ⊤` under `cellread`, with `later` a `foreign` with no
    words that runs its function from a timer, lets the contents escape and is refused, with a park
    after it or none. Before, the lambda's own part dropped all that its call of `later` did, and
    beside a writer fiber the plain and release builds printed `4;1,2,3,9` where a copying build
    traps (`run/WordedRowJsNestedLoan`, thirty-four rows: `Js.finally`'s body and its cleanup,
    `Js.pure`, `Js.each`, `Js.finally` inside `Js.finally`, a local function that `Js.finally` or
    `Js.pure` runs or the row calls, one inside the lambda, a lambda the row made that the lambda
    hands, a lambda that captured one that reads the list, a wordless function of the platform, a
    field of a record and an element of a list the lambda captured, what a local function and a call
    of core answer, a wordless function of the platform handed a record that holds the lambda,
    `later` under a name the row gave it (a join of two arms, what a call of core answers, handed to
    a wordless function that calls it), `later` handed to a local function of the row that calls it,
    or under a name, or that makes the lambda itself, under `Js.finally` and `Js.each`, `later`
    handed to a lambda's lambda by `Maybe.map`, `List.map` and a local function of the row that
    reads it out of a value, the list handed by `List.map` or a local function to a lambda that
    hands `later` a lambda that keeps it, a lambda that keeps the list handed by a local function or
    `Maybe.map` to `λf → later f` or `later _`, and the first with no park;
    `build/bad/WordedRowJsNestedLoan`). What such a function hands JavaScript that is no function
    stays JavaScript's, as at the top level: `Js.finally (λ⊤ → peek l0) λ⊤ → ⊤` followed by a read
    of the cell after a sleep stays, and so does a kept lambda that reads the cell when it runs, or
    keeps only a count and a copy, a local function handed a function of beni's that runs what it is
    handed at once, and a wordless function that runs its function parameter with its other one
    (`run/WordedRowJsParksTrue`). A value that holds a function is kept whole, on the pessimistic
    side: `rec = { g = λ⊤ → note (List.length (Ref.get r)) }; Js.finally (λ⊤ → later rec.g) λ⊤ → ⊤`
    is refused, for the caller reads the escape of its capture `rec` whole (`ownEcho`), the handle
    `r` with it, where `later rec.g` at the row's top level stays (#3180). Reading instead each
    capture that the function's whole contract lets escape, as was first tried, refused that first
    row, for `peek`'s escape is in the whole contract, and missed `Js.pure` and a local function.
    `core/` and every module of every shipped platform check unchanged. It reads the routes named
    here and no other: the keeping is a fact of no whole contract, for a wordless callee's words say
    it only runs its function, so each route by which such a callee reaches a call is a reading of
    its own. A function that keeps through what its function parameter answers (`mk λg → later (g
    ⊤)`), or hands `later` to its function parameter (`apply2 λg → g later`), a partial application
    of a local function that keeps (`keep _ ⊤`), and a lambda that calls a local function of the
    lambda that keeps (`λx → keep x`) are not seen; a fact of the contract that travels as an escape
    does would see every route (#3184).

    What it does not see, each on the pessimistic side or on the words' side, where the words are
    trusted (above): a root between an
    atom's first and last root that such an answer made (`Atom.via`, `via2`) is read as the body's
    own; a body with no parameter, and a body whose walk gave up, are trusted as before (a walk that
    gave up made no contract to compare); a position, above; a wordless body of another module that
    reaches JavaScript, whose own part is not published, is JavaScript's whole, so what a worded
    body does through it is not compared (#3150); the words of a callee of `Js`, above (#3149). *Before, a body that reaches JavaScript was not compared
    at all, and a caller read its words: `same xs ys = _ = peek ys; xs` under `fresh` let the caller
    push onto its own `xs` (`run/WordedBodyJsAnswer`). Compared whole, as lane fix375 tried, twenty
    rows of `core/` were refused, because a worded callee such as `Js.from` or `Js.call` brings its
    pessimistic words into the walk.*

    A body that reaches none and whose walk gave up or passed a limit has nothing to check its words
    against, and an importer trusts them all the same: it is refused. (Where its module publishes no
    contract, past the layout limit, no importer reads the words, and nothing is refused.)

    *Below*, as callers read a contract (`Contract.zig`):

    - **a parameter's flags**: where the walk reads a location (`flag_r`), the words read it —
      `unused`, and `shallow` below the storage, say that they do not; where the walk writes it
      (`flag_w`), the words write it (`written` at the storage, `consumed`); where the walk lets it
      escape (`flag_e`), so do the words (`escaped`, `aliased`, a cell's words, a placement with
      nowhere to go); where the walk answers it (`flag_a`), the words read or answer it. `flag_s`
      is read through the function parameter's `free`, below;
    - **the result's sources**: each source of each location of the walk's result is named by the
      words' sources at that location — a parameter location by itself, at the same position or at
      none (`position` claims one only where the walk found it); a function parameter's answer by
      itself; `outside` (a top-level value or JavaScript's) by `outside` alone, since a caller of a
      `fresh` row writes a value every reader holds; a cell the body made by `outside`, or, where
      the body did not let it go, by a new cell of the words, a parameter location or a function
      parameter's answer (each of which a caller writes only where it may write what it handed);
      and one new cell at two locations only where the words name one site for both (`exclusive`
      names one for each);
    - **the contract's claims**: where the walk is `nonlinear` by a parameter's cell at two
      locations, `casts`, or can answer an object that was there before the call (`old_result`),
      the words are too;
    - **a function parameter's use** (`Contract.Fn`), entry by entry: each parameter location or
      answer the walk hands, the words hand; a cell the body made that it hands and also answers,
      likewise, so that a caller sees what its function kept of the answer; where the words say
      that the owner reads it no more (`free`), the walk does too, and hands no `outside` cell
      the words do not; and where the walk calls the function, loses it, lets its answer escape
      or writes a cell after it handed it (`called`, `lost`, `ans_escapes`, `rewrites`), the words
      say so;
    - **every other fact of a function parameter that a caller reads** (*amended 2026-12-24*,
      #3161, code reader cr64, blind round MA's F3; #3160; `Check.falseFnUse`), in a body whose
      walk is compared whole (one that reaches no JavaScript, and an alias compared with what it
      names; a body that reaches JavaScript is trusted by its words there, and a write it accepts
      on its callers' ground is refused at its line, §7). The words give each fact a value, and a
      walk whose value is less pessimistic for a caller is refused. A caller of a walk reads them; a
      caller of words reads the words' value, so a fact the walk has and the words do not is one no
      call judges:
      - `ans_own` (and `ans_own_at` with it): the body writes in place what the function answers,
        on its caller's ground (rule 8, *A write of what a function parameter answers*), and asks
        the caller to judge the answer. No word asks it, so such a body is refused, whatever its
        words: `grow ys g = List.length (List.push (g ⊤) (List.length ys))` under `borrowed List
        Int, (⊤ → List Int) → Int`, `once` or `many`, and `List.push (g ⊤) 1` with `g = λ⊤ →
        shared`, wrote the caller's `xs` and the top-level `shared` in place (`run/
        WordedFnAnswerOwn`, `build/bad/WordedFnAnswerOwn`; the twins that write a copy,
        `run/WordedFnAnswerCopy`). *Before, no comparison read it.*
      - `within`: the body runs the function within the call. A caller reads a function that its
        holder loses or keeps (no word, `escaped`, `aliased`) as run only past the call
        (`Frame.ranWithin`), so where the words lose or keep it, the walk must not run it within;
        `once` and `many` say that it is called and not kept, which a caller reads as run within
        (#3108).
      - `kept_out`, where the words do not lose the function (a caller reads it only there,
        `Frame.startedAt`); `runs_on` and `defect`, which no word says.
      - `forks`, `starts` and `before`, where the words say them: no word says `starts` or
        `before`, and only core's `Task.spawn` rows say `forks`, by name.
      - `once`, the word, and a cell's callback (`cellupdate`, `cellmodify`, `Fn.once`): the walk
        runs the function at most once in each call, by one call or by handing it to one holder
        that runs it once, and hands it to no other (`Fn.runs_once`). A caller reads the word
        `once` as `many`, so a false `once` gives no wrong answer, but the word is a claim and is
        checked. Two calls in two arms of a `case` count as two (the walk counts each call it
        walks): such a body is refused on the pessimistic side. A row's `runs_once` is what
        its words say (`once`, `cellupdate`, `cellmodify`), so a holder that runs it once is
        also a row whose words say `once`, and an alias of such a row under its words is true.
      - `single` and `hands`: a row's `single` is false and its `hands` empty (no fact), the
        pessimistic values. `after_call` is read by no caller.
      - Not compared, as *What it does not judge* below says: `taken`'s `free`, which the word
        asserts (a body that reads again what it handed a `taken` function is a false row the
        comparison does not see; a platform's `taken` is trusted, amended 2026-12-25, above).
    - **an `entry` row** (rule 13): only its record, parameter 0, is the runtime's protocol and
      is not compared; each other parameter and the result are, as any row's (*amended
      2026-12-24*: before, the whole row was skipped, so `entryWrites app xs = List.length
      (List.push xs …)` under `borrowed` wrote the caller's `xs`; `run/WordedFnFacts`).
    - **the functions held below a parameter** (`Contract.held`; rule 2, *A function held in a
      value*): no word describes them, so a caller does nothing with them at the call and reads
      only the `top` use where they went into the value. Where the walk writes their answer in
      place (`ans_own`), lets it escape (`ans_escapes`), calls one as a method of its record
      (`receiver`), or runs one within the call (`within`, `runs_on`, `defect`), the body is
      refused: `r.mk ⊤` written in place under `{ mk : ⊤ → List Int }` wrote the caller's list.
    - **the body's fiber facts** (§13 item 12): a row's `runs_on`, `hosts` and `hosts_forked` are
      false, so a walk that has one is refused: `hostsMasked`, whose body makes a cell and runs a
      writer of it under `Task.uninterruptible`, and `masked g = Task.uninterruptible g` under
      `many`, reach no JavaScript by the edges above (`run/WordedFnFacts`). The moments of §13 item
      11 are not compared: a row has none but its cell's callback, which its words state (item 11).
      *(Superseded 2026-12-25 by the next bullet, #3172: they are.)*
    - **the points inside the call where code of the caller runs** (*amended 2026-12-25*, #3172,
      blind round NA's F1; `Check.falseSwitch`), in a body whose walk is compared whole. A caller of
      the words plays the words' moments and the call's own switch point, which comes before all
      that the row does (§13 item 11 (B)). So a fact of the walk about a point of its own is one no
      call judges, unless the words state it:
      - **the mark of a cell's handle** (`flag_m`, §13 item 12): the body keeps a value of the
        contents across a point where another fiber can run, and another fiber writes it in place
        there. No word states a mark, so such a body is refused: `f r = (l0 = Ref.get r; Io.sleep
        20; List.length l0)` under `cellread`, and under `borrowed`, beside a fiber that pushes onto
        the cell, printed `4` where a copying build prints `3`; so did a park that is
        `Task.yieldNow`, `Deferred.wait`, a spawn and a join, a park in the function the caller
        hands, in a wordless function or in a row of another module, a kept value that the body
        stored (`Ref.set r xs; Io.sleep 20; List.length xs`) and one read after its own `Ref.update`
        (`run/WordedRowParksLoan`, `build/bad/WordedRowParksLoan`). The same body with no words
        publishes the mark, and its caller refuses the writer (`call`);
      - **a moment** (§13 item 11 (B)) that shows the caller's code something the call's switch
        point does not (`Frame.parkNews`: a source not the cell's own, a stale one, a write before
        or after it, a fork before it), and a park of no handle where it names an answer of a
        function the body still reads after it or comes after a fork (what its play reads, (F),
        amended 2026-12-17), unless the words have a moment of the same kind on the same handle
        that names all of it (the run of a cell row's callback): `lengthAfter k = (a = k ⊤;
        Io.sleep 20; List.length a)` under `many` (`build/bad/WordedRowParksAnswer`; `run/WordedRowParksAnswer`, accepted, since #3341).

      A park and a mark are of another fiber, which runs inside a call only where the call can
      suspend: the scheduler runs another fiber only when the running one parks, and `Task.fromHost`,
      by its contract, drains only in a host's callback that nothing is beneath, never inside a
      call (that an impure call is a switch point, item 12, is a frame's reading on the pessimistic
      side). So a body whose effect cannot
      suspend (`Dispatch.effectDecl`, `own` `no`) has its parks and marks not compared: its walk
      makes one at each impure call (item 12, *A switch point*), and no fiber runs there inside it.
      `Ref.update ref f = set ref (f (get ref))` keeps `f`'s answer across `set`, an impure call,
      and stays; so does `peeksTwice r = (l0 = Ref.get r; n = List.length (Ref.get r); …)`
      (`run/WordedRowParksTrue`, which also keeps the rows that read the cell again after the
      park, keep a copy, or update the cell after it). Its runs and forks of a function parameter,
      and a body whose effect is `yes` or `poly` (it suspends where a function it is handed does),
      are compared. `core/` and every module of every shipped platform check unchanged. The remedy
      the refusal names is to remove the words: a body that reaches no JavaScript needs none, and
      its caller then reads its walk, marks and moments with it (`run/WordedRowParksTrue`'s
      `sleepsNoWords`, beside a writer of a copy); an `entry` row, whose words are the runtime's
      protocol, is told only to read the cell again. *Not yet compared:* a body that also reaches
      JavaScript, whose own part (*What a worded body that reaches JavaScript does itself*) keeps
      every mark and moment of its walk, including those at a call of JavaScript, which its words
      are trusted for (`Deferred.wait` and `Task.join` park in `Js.suspending`); telling the two
      apart is #3174. *(Amended 2026-12-25, #3174: it is, by its own part, which keeps the
      marks and moments the body made itself; *What a worded body that reaches JavaScript does
      itself*, above.)*

      *Amended 2026-12-25 (#3174): why no fiber runs inside a body that cannot suspend.* In a
      fiber of the program's scheduler it is the scheduler's own rule, not only `Task.fromHost`'s
      contract: each such fiber runs inside `drainNow`, and the scheduler keeps `scheduled` set
      from the moment work is queued until the queue is empty, so a `Task.fromHost` called there
      runs its function and drains nothing (`core/Task.beni`, `schedule`, `drainNow`).
      `run/WordedRowFromHostNoDrain` pins it: a row under `cellread` keeps the cell's list across
      `Task.fromHost g`, whose `g` resumes a parked fiber that pushes onto the cell, and prints the
      copying answer in every build; a scheduler that drained there would print `4`. In a fiber of
      a scheduler of the program's own (`drainS` leaves the program's `scheduled` as it is) and
      outside every fiber (a host's callback, a page's `update`), `Task.fromHost` entered with the
      program's queue empty drains it when its function returns, so there the exemption rests on
      `fromHost`'s contract (it is called with nothing beneath it), which nothing checks. Every
      program tried that would drain a writer of the cell there was refused before it, for other
      reasons (the writer goes where the walk does not follow it, the entry's cell is the
      runtime's, a call runs under a scheduler of its own, the cell gets another holder); giving
      the exemption a check is #3175.

    **A worded row whose own body reaches no JavaScript** (*amended 2026-12-24*, #3160). A row that
    hands a parameter to code no walk sees (`handsUnseen`: a parameter with no word or `unknown`,
    a function parameter with no word, the result word `unknown`) made each body that called it,
    or was an alias of it, reach JavaScript, so its answer was JavaScript's and not compared:
    `viaSame3 xs ys = same3 xs ys` under `fresh`, with `same3 : returned List Int, List Int →
    List Int`, let a caller push onto its own `xs` (`run/WordedFnFacts`). Where that row is a beni
    body that reaches no JavaScript itself, its words were compared with its whole walk where it is
    declared, so no code it hands a parameter to is unseen: its edge counts not (`Check.reachesJs`,
    which reads the module again until no such row of its own is added; `Check.seenRow` for
    another module's, by `Published.js`), and a caller reads it by its words, as any row's. Its
    words then hand that parameter everywhere they say (`viaSame3`'s `ys` escapes), which the
    caller's words must say too (`run/WordedFnFactsTrue`). `Mod.jsCallee`, which a body that
    reaches JavaScript reads, is as before. A row with no contract (its module publishes none, at
    a limit, or its group failed) was not compared, so it stays unseen (`run/WordedFnFactsLimit`;
    before, the check read its missing contract and stopped with a panic).

    What it does not judge, each by its reason: a **count** of cells the body was handed (`twice`
    at a location where the walk has only parameter locations, function answers or `outside`, and
    `nonlinear` that only a cell at two places of one summary location makes), since a word that
    states positions (`returned`, one `stored`, `copyof`) asserts it as `taken` does and no walk of
    a permutation or a merge derives it. Where a cell the body made is at the location, it can be
    the one at two places, so the count is judged: `fresh exclusive` over `[ t, t ]` is refused, and
    so is `List.push (List.push xs t) t` beside handed cells under `written returned` and `stored`: `List.swap`'s two `set`s read the element they put back as
    at two places, and `sortWith`'s merge does the same (a body that stores one value twice beside
    a `written returned` list is a false row the check does not see, `bench/ownership-sweeps/
    worded-bodies.mjs`'s `twice`; in a platform that is its author's defect, amended 2026-12-25, above);
    `taken`'s `free`, asserted for loops that hand each position
    once; `entry`'s record, a protocol of the runtime, judged at the program's entry (rule 13; the row's other parameters are compared, amended 2026-12-24); `Record.copy`'s
    `copyof`, applied by its caller's own rule (`Frame.recordCopy`); and, **in a module of core
    only**, a new cell at a location of a **type variable** (`Loc.Kind.var`) where the walk does not
    cast, at the result (in a count) or handed to a function parameter (`Check.phantomAt`). A body
    of core gets a new cell at a type variable from the element location of an empty list it made
    (`[]`), which the walk reads as one, or from a row of core that names one there, and each of
    those makes none: `List.builder`'s holes (`fresh exclusive Builder a`), a key (`Dict.keyIndex`,
    a key holds no cell, §12), an empty dictionary, the words `fresh` beside `copyof`
    (`Record.copy`) or a callback's `aliased` answer (`Task.raceOk`, `Task.timeout`), which names
    the cells that are there, and `Js`'s rows, which answer JavaScript's primitives (`same : … →
    fresh bool`) or never answer (`throw`). A safe build stops at a row of core that names a new
    cell at a type variable of its result and is not one of those (`Check.core_phantoms`, §9). A
    platform's row can answer a real one (`foreign make : ⊤ → fresh a`, whose JavaScript answers
    `[ 1 ]`), so a platform's body is judged in full: `dupe ⊤ = x = make ⊤; [ x, x ]` under `fresh
    exclusive List a` is refused. `List.sortWith` met the over-reading once `slice`'s call of
    `clampIndex` (two `Int`s) stopped reaching JavaScript: its walk answers the element location of
    `slice`'s `[]` and of `merge`'s builder at `[*]`, beside a count it does not derive (#2575),
    and hands them to `cmp`. A word that says "new storage, no cell below", and a reading of `[]`'s
    element location as holding none, would end the exemption; both change contracts the walk
    publishes, and they are the owner's decision (#2578; research report 164).

    **A call that never answers** (*amended 2026-11-24, #2652*). `Js.throw : escaped Value → fresh
    hollow a` answers no value, so its result holds none (`hollow`, §12 item 8), and nor does a
    walked body whose every answer is a throw's (`Debug.todo`). Before, `throw`'s `fresh` named
    one new cell at every location of the result, so an arm of `update` that is `Debug.todo`
    answered one cell at each model location and in the command, no model location was the
    model's alone (rule 13, `freshOwn`), and every write of `update` was refused
    (`browser/tea/DefectInUpdate`). An arm of a join that throws is no run that answers.

    **A declaration with no parameter whose body is a function** has the contract of that function.
    A lambda's or a partial's (`peek = λd → …`, `peek = at _ 1`) is its walk, judged as any body's.
    **An alias** (`same = keep`, `peek = Help.inner`, in this module or another), whose body is a
    name of a function, has the contract of the function the name reaches through names with no
    words (`Mod.calleeOf`): `keep`'s walk, or its words where it has words. So the alias's words are
    compared with that contract (`Check.aliasWord`), by the same *below*, and where that function
    reaches JavaScript, so does the alias, and it is not checked. Where the function has no
    contract (its walk gave up, or its module passed a limit), no word of the alias can be checked,
    and it is refused, as a walk that gave up is. Where the function's contract has other layouts
    than the words' (`keep : a → a` under words at `List Int`), the comparison needs the contract
    at the alias's types, which no walk made: the alias is refused too, and the refusal names the
    fix, the alias written with its parameters (`same l = keep l`), whose walk is at those types.
    No shipped row is an alias. Any other function value with no parameter (`if True then keep
    else keep`, a `let` or a `case` that answers one, a field `table.f`, a call's answer) has a
    walk of the value, not of a call of it, at other layouts than the words': refused, with the same
    fix (`Check.falseWord`). *Before, a walk whose contract had other layouts than the words' was
    not compared, which left every alias and every such value unchecked, and its callers trusted its
    words (blind round AO, and the second review of research report 164; `run/WordedBodyFalse`'s
    `aliasSame`, `ifSame`, `fieldSame` and their twins).*

    A body whose walk is more pessimistic than the truth — a callee whose words are
    conservative (`List.length` says `borrowed`, not `shallow`) — is refused where its words are
    sharper than the walk can show: a refusal, never an acceptance, of the platform's own code.
    *Before, a worded body's contract was its words whatever the walk found, so `peekBody` above was
    accepted and its caller trapped under the sanitiser (`run/WordedBodyFalse`; its true twin is
    `run/WordedBodyTrue`).* No row of `core/` or of a shipped platform is refused, and no verdict of
    the ownership roots changes (research report 162).

    **What a function is handed** (*added 2026-12-07, #2569*). A function parameter the words do not
    describe is handed every cell of every parameter, the function itself among them, so where the
    function lets its argument escape, every cell it captured escapes with it, and a cell it captured
    is shared (§13 item 8) at the call that runs it. The checker's word **`iterates`** in front of a function
    parameter says that the row hands the function what parameter 0 holds, or a value from outside
    the program, and nothing of another parameter (`Check.wordedFn`, `iteratesParam`): `each :
    escaped Value, many iterates (Value → ⊤) → ⊤`, whose JavaScript is `for (const x of xs) f(x)`
    (`core/Js.js`, `each`): `f` gets each value that iterating `xs` yields, which `xs` holds or the
    host made, and never itself. Lowering takes it in front of a function parameter after the first,
    where the first parameter is a value and not a function, once (`own_iterates_word`,
    `check/bad/core/MisplacedIteratesWord`), and keeps it in the checker's column, so v1 and v2 read `each` as
    before while they ran. Before, a function that `Js.each` ran and that read its argument with `Js.to` (which lets it
    escape) shared every cell it captured, and a program's function that a platform's `forEach` ran
    through it, writing a captured `Ref`'s contents, was refused (`run/EachHandsElements`; its live
    twin iterates the cell's own contents while the function pushes onto them).
11. **No fact by a name** (`methodCall`, `evidence`, `derivedEffect`, `Check.edgeEffect`, `Check.isSender`):
    a method call or an operator runs the code the dispatch table names: a declaration is a call of its
    contract; a function the compiler derives (`eq`, `compare` of a type that declares none, a codec)
    reads its operands and calls its evidence **and the declared methods of the parts of its type,
    directly, at any depth** (`static-dispatch-spike.md` §3.3: derivation is structural and recursive);
    a derived codec (`Edges.Edge.codec`) is a function of `⊤` that answers a codec, so a call of it
    reads nothing: the code that later runs the codec's workers on a value runs a function it has no
    contract for, so the value escapes there (§3.2), and every function those workers run — a `via`, a
    function in a `codec` value that a type's module declares — is in the default location (§6.14);
    a method declared as a constant (`pub eq = keeper`) has no fact here, since its contract says what
    its value holds, not what a call of it does, and is read as code with no contract;
    a call of an evidence parameter (`a.eq` under `where a.eq`) reads its operands, because the caller
    that handed the evidence was judged; anything else is unknown code. **The evidence is judged at
    every instruction whose dispatch site carries it**, whatever the form of the callee: a call or a
    reference of a declaration, a call of a local function generalised over a `where` (a lambda, a
    local definition, a `_` placeholder: its emitted code takes the evidence as hidden parameters, and
    the call hands it in), a reference to such a local handed as a value (`List.map xs f`, where no
    call applies it), a method call and a return-type dispatch. An evidence parameter of a `let`
    binder is a parameter as one of a declaration is: the local's callers handed it and were judged,
    so evidence handed on through a second local, or stored in a closure that escapes, was judged
    where it was first handed. *#2601: the walk read a site's evidence only where the callee was a
    declaration, so `f = λk → addOnce k xs; f Sink`, with `Sink.add` writing its parameter, was
    accepted and wrote `xs` in place; so were `λp q → p == q` over a user `eq` that writes, `λl →
    List.sort l` and return-type dispatch through a generalised local.* A safe build checks that
    every site of a walked declaration that carries evidence was judged (§9). The functions that derived code
    calls are the edges of the site's terms, through the body of each derived row of the module, each
    term once (`Check.termEdges` over `Edges.termsEdges`); a derived row of another module is read by
    the fact that its module published for it (`Contract.DerivedFact`), and a row with no fact can write
    and keep. What those functions can do (`Contract.Effect`, read off each one's contract) is applied
    to the operands, which each is handed a part of once: where one keeps, or has no contract, each
    operand escapes; where one writes, every cell of each operand is a demand at the call, with the
    other operands as its other operands, and a cell at two places of an operand is refused (the
    derived code reads the second place after the method wrote the first). Return-type dispatch
    (`type_dispatch`) runs its callee the same way. Evidence (`where`) is called by code the walk does
    not follow, any number of times, with values it does not own: a function that writes or keeps a
    parameter is refused where it is handed, and so is one with no contract, and one that stores into a
    cell it is handed (`Contract.renew`, §13: `Ref.set` as `where a.set`), which writes and keeps there
    (`Check.edgeEffect`). *Amended 2026-12-31 (#3437): a declaration of a function type with no
    parameters — an applied function (`eq = (k = 1; λx y → …)` under a `where`, which each call reads
    and then calls) or a constant (`pub eq = keeper`) — whose contract names every function its body
    can answer (`Contract.answers`: each a known code whose captures hold no cell, or a declaration)
    is, to the code that runs it, a call of one of those: the join of what their contracts say a
    call does (`Check.answersEffect`), read as a function's contract is. The sentence above that a
    constant has no fact here holds only where its contract names no answer. Its body runs with no
    parameter, so it is handed nothing it could write or keep; what the function it answers does
    with what it is handed is that function's contract. So `[ Box 1 ] == [ Box 1 ]` over such an
    `eq` that writes nothing is accepted (`run/AppliedMethodEvidence`), and one whose answer writes
    its parameter is still refused, now by that fact (`run/AppliedMethodEvidenceLive`). A direct
    call, a method call and an operator of such a declaration still read it as code with no
    contract, so their operands escape: #3442.* *Amended again 2026-12-31 (#3442): a direct call, a
    method call and an operator of such a declaration whose contract names one function only, of as
    many parameters as the call has operands, is a call of that function, with its contract
    (`Frame.declCode`): a lambda's captures are values outside every frame, since none holds a
    cell (a schema that decodes to new cells is made again, as `madeOf` makes it), and a
    declaration is read by its own contract; a reference of such a declaration is that function
    (`Frame.appliedVal`), so `g = eq` then `g a b` is a call of it too. So an applied `eq` that only reads lets
    the push after `Box xs == Box ys` write `xs` in place (`run/AppliedMethodCall`), and an applied
    `first = (k = 1; λx y → x)` answers its first operand, so the push is refused where that answer
    is read after it (`run/AppliedMethodCallLive`). Where the contract names several functions (an
    `if` of two lambdas), or none, the call is still to code with no contract.* *Amended a third
    time 2026-12-31 (#3458): where the contract names several functions, each such a function of as
    many parameters as the call has operands, a call runs one of them, so it is a call of one code
    whose contract is the join of theirs (`Contract.join`: every flag and every source of each,
    `Frame.declCode`), as a join of walks of one code is. Only where they are of one module and one
    signature (no join keeps two layouts), with captures of one kind at each position (`outside`,
    or a schema made again), each following the same function parameters and functions held below
    them (a join reads one not followed as bottom), and none is read by a fact of its own name that the join does not
    carry: a worded or platform declaration, a runner of `Js`, an identity the build writes, the
    program's entry, or code that JavaScript can run past its words (`Frame.plainAnswer`). So an
    applied `eq = if flag then (λx y → …) else (λx y → False)` that reads its operands lets the
    push after `Box xs == Box ys` write `xs` in place (`run/AppliedMethodJoin`), and an applied
    `pick = if flag then λx y → x else λx y → y` answers either operand, so a push is refused
    where that answer is read after it, whichever operand the list is (`run/AppliedMethodJoinLive`).
    A function of such a join that writes its parameter is refused where the body answers it (a
    function that writes goes where the walk does not follow it), as before. A reference of such a
    declaration that no call applies is still one of several functions (`appliedVal`), and a call
    of a local bound to it is to code with no contract.* The runtime's `send` is
    the alias with the word `sender` (`platforms/browser/Browser.beni`, and `platforms/browser-base/Hosted.beni`, whose `Send` every renderer's `Cmd.Send` aliases), followed through aliases of it;
    a message sent is given up, so each cell of it is a demand (`callParam`). No declaration is read by
    its name, and no method is read as read-only because it is derived, but two: the decoding runs of
    rule 14 (*What a decoding run answers*), and a call of `Js.from` or
    `Js.to` of the core package is its argument, since the build writes it so (`Mod.emitsArgument`, the
    key of `js/JsIntrinsic.zig`; §3.4, *What a value was made from*). The fact is of the code the build
    writes, which no word of the rows can say (`returned a → Js.Value` is as true of a row that answers
    `[a]`); the value of such a call is read at the reading's type where it is read (`narrowed`). *Report 118 §4.6: the text said
    that a derived method calls its evidence, and the walk read it as code that only reads its operands;
    a derived `eq` of a tuple or of `type W = W T Int` calls `T.eq`, which no walk saw.*
12. **Markup** (`evalInner .markup`, `formCalls`, `runtimeCall`, `call` of a markup primitive): the value
    of markup is `unknown` over the values of its holes and over the arguments of a hole that calls a
    top-level function (a helper the platform may call where it renders, `language.md` §11.6; a hole
    of text is one too): the runtime reads them when it renders the markup, after the frame that made
    it, so until then whoever holds the markup holds them, and a write of one of them before the
    render is refused. A lowering may evaluate a hole's expression where it renders, from the values
    the expression reads (the `dom` lowering's block of a root's inputs, `backend.md` §15.4), so the
    markup holds **everything a hole's evaluation can read**: every local and capture it reads, and
    every closure it makes, which holds what it captured (`closureOf`; #2505, research report 123).
    **Every value at an item of markup that no row of the dispatch table names as an attribute** — an
    event's handler or message, a component's prop, a spread of attributes — escapes, whatever
    expression made it (`keptItems`): the runtime keeps it after the render, and calls or sends it
    after `update` has run (two clicks in one task, an event that bubbles through two handlers;
    `boundary.md` §9.4.8 counts each as escaped where the markup is made). A component's children are
    a prop (`children`, `language.md` §11.8): everything their holes read escapes. A hole's value
    that is built here, or a function that answers anything but markup, escapes too, and so does one
    of several values (an `if` or a `case`) of which one arm is such a value (`keptHole`; research
    report 148: a `join` was read whatever its arms were). **The runtime
    calls the functions the markup gives it with items of the markup's own values** (`boundary.md`
    §9.4.8, *The render*): a `For`'s row function and key function with each item of `each` (and a
    row's position), a `Show`'s body and key function with the value in `when`. Each is **applied to
    those items as at a call site** (`formCalls`, `runtimeCall`, rule 2): what its contract lets
    escape escapes, what it hands a function is supplied, and a function with no contract is unknown
    code, so the items and the function escape. The function is also in the default use (`mention`),
    so one that writes its parameter is refused: the runtime can call it more than once with one
    item. The other functions the runtime calls are handed nothing of the frame: an event's handler
    gets the event, and `Html.map`'s function gets a message, which is an event's message or a
    handler's answer and so holds only escaped cells and new ones. A markup primitive of the
    vocabulary (`Html.map`) answers markup that holds each of its arguments; the markup it is handed
    does not escape, and every other argument (`map`'s function) does. **The markup the runtime
    renders holds none of its holes after the render.** This rests on the platform rule of
    `boundary.md` §9.4.8 (the owner's decision, 2026-11-13): a runtime reads a hole's value only
    while it renders the markup, and keeps no list from a hole to read after that. The checker cannot
    see a runtime, so it trusts that rule, and each platform's fixture tests it. The rule is used at
    one place: the entry (rule 13). **A value that the lowering keeps beyond the call is held by the
    root** (`binding`, `Check.Options.kept_lets`): a lowering that evaluates a root's values itself
    (`groups`) can keep a `let` of the enclosing function that only the root reads, and read it at a
    later render (§6.14, *What a lowering keeps*); and the compiler keeps a `let` of a program's
    `view` whose body is a branch in a slot that every binding entry of a pass reads, for a
    lowering that asks for such slots (*amended 2026-12-12, #2975*). Each such `let` escapes where
    it is bound, so no write of it, or of a cell it shares, runs in place, in that call or a later
    one. The lowering says which `let`s it keeps; the checker does not guess.

    **A handler read at the event** (*added 2026-11-27, #2657*; `eventCall`, `Mod.viewRoot`,
    `Enforce.keptByLowering`). A handler that the runtime keeps is a closure made at the render, and
    it reads what it captured when the event fires, after `update` wrote it: so it escapes. A
    lowering can instead evaluate the handler where the event fires, from the values the `view` is
    handed then, and keep nothing of the render for it. Then the closure of the render is never run,
    and the handler holds none of what it reads: its run is a call, made at the event, whose answer,
    the message, escapes (the runtime sends it to `update`, and can queue it behind a dispatch). The
    checker reads an event so where three positive facts hold, and keeps the handler otherwise:
    1. the markup is the whole body of a function — a declaration, or a lambda — that one of two
       positive facts names (`Mod.viewRoots`): (a) its module names it only as a field, whose type
       answers markup, of a record written as the one argument of a call of an entry (rule 13);
       or (b) it is a declaration its module names nowhere, which other modules show, and each
       of them names it only as a piece of a view's markup: the callee of the value of a hole (a call, or a method call whose site names it)
       that one of its own view roots reaches through elements and fragments alone, or the
       first argument of an `Html.map` call that is one, at any depth (`Mod.checkPieces`; the
       module publishes (b)'s declarations, `Published.views`, and an importer refuses every
       other reference to one, `call`, a method call elsewhere and every evidence term that names one among them). In both, no other instruction names the declaration, no
       method call or evidence of the module names it (the `Dispatch` terms), no `via` keeps a
       name unresolved, and the build is not `--library`. *Amended 2026-11-27 (#2712, code
       reader CR15's U2):* before, (b) was the absence of other names alone, and only the
       `inline` lowering's own limits (another module's function stands only as pieces) kept a
       `pub` helper out of a row, an arm or a helper's call that keeps a render's closures
       (`check/bad/inline/ViewOfAnotherModuleInRow`). *Amended 2026-12-28 (#3282):* (b) names
       only a declaration whose root markup holds, among its own values, a handler that the
       lowering reads at the event (fact 2; `Mod.readsHandlerAtEvent`). A view with no such
       handler reads nothing at an event, so nothing of this rule is asked of it: it is not
       published, and an importer shows it as any helper's markup, through a helper of its own,
       in a row or an arm, held as markup holds its holes' values (`browser/inline/ImportedViewNoHandler`).
       Before, a module with any handler read at the event published every such declaration,
       and an importer refused every reference to one outside a piece;
    2. the lowering says, of that event, that it reads the handler where the event fires
       wherever it writes such a root (`Lowering.reads_handler_at_event`, `boundary.md` §9.4.8,
       *A handler read at the event*; its default keeps every handler). `inline` says so of an
       event on an element that the root reaches through elements and fragments alone, in a root
       with no `let`: the page of a program, or the pieces another module's program shows, where
       no row, arm, region, `Show` or helper's call keeps a closure or an argument of a render
       (`browser-inline.md` §8.3, §8.4);
    3. the handler is a known function of one parameter: it is applied to the event's payload,
       which holds no cell of the frame, as at a call site (`applyAt`), and what it answers
       escapes. A message that is no function escapes as it is; a function that no rule follows
       escapes whole, as before.

    The handler stays in the default use where it is evaluated (`mention`), so one that writes
    what it is handed or a cell it captured is refused as before. *Before, every handler escaped,
    and a write by `update` of a field that a `view`'s handler read was refused, though the
    handler read the field again at the event (`browser/inline/KeptHandlerSameField`,
    `PointerInput`, `PieceHandler`, `PieceHandlerCell`, `PieceHandlerReplaced`). An earlier
    attempt read every handler so, and was withdrawn: a keyed `For` row, a keyed
    `Show` body and a helper shown in an arm keep the closure made at the render, which a removed
    row still runs after `update`.*

    **A hole evaluated once** (*added 2026-11-27, #2657*; `Frame.holeOnceMarkup`, `dropWritten`,
    `Enforce.keptByLowering`). Markup holds every value a hole's evaluation reads because a lowering
    may evaluate the hole again, or later, from those values. Where the lowering says that it
    evaluates a hole at most once in each evaluation of the function the markup is in, from what
    that evaluation made or was handed and never from a value an earlier evaluation read
    (`Lowering.evaluates_hole_once`, `boundary.md` §9.4.8, *A hole evaluated once*), the old value of
    a cell that the hole's own evaluation wrote is read by nothing but another evaluation of the hole.
    So a value the evaluation read, or handed to a helper's call in the hole, of which every cell
    (`allLeaves`) is a cell that a write of that evaluation names, made at a call that is not pure and
    total for certain (`Mod.notTotalCall`, `Enforce.notTotalCalls`: a callee the checker did not prove
    total, or a list append), is no value the markup holds; the hole's value, a closure the hole makes,
    and every other value it read stay held. A pure, total value is evaluated where the lowering
    likes: eagerly in an arm the branch does not take, or again where an event fires from an argument
    of a helper (`browser-inline.md` §8.2); so its writes do not count. (Until 2026-12-30 a `Dict` writer was
    total, and this was where its writes were dropped. Since #1034 a core `List`, `Dict` or `Set` writer is
    not total, `Totality.isCoreWriter`, so no core writer is filtered here today; and since #3460 nor is a
    declaration outside core that makes a record update, `browser-inline.md` §8.2, amended 2026-12-31:
    before, a helper that updated its record parameter was total, so a call of it in a hole did not
    drop what it was handed, and the caller's write was refused, `browser/inline/RecordUpdateHelperCall`.) The checker
    reads a hole so where two facts hold:
    1. the markup is the whole body of a declaration with parameters, or the markup of an arm of an
       `if` or a `case` (no `let` around it) that is a hole's value of such markup, itself read so,
       through arms alone (`holeOnceMarkup`): a `let`'s markup, a constant's and an argument's are
       evaluated where a hole shows them, which can be twice;
       and no other operand of an `if` or a `case` on the way reads a local that can hold a cell
       outside a call that is not pure and total for certain (`siblingsReadEagerly`): a lowering
       evaluates such a read eagerly, in the arm not taken, after the arm's writes (*amended
       2026-11-27, #2657*: before, `{if c then <b>{Dict.size ((λq → Dict.insert q "zz" 1) d)}</b>
       else <b>{Dict.size d}</b>}` was accepted, and the eager `Dict.size d` read the inserted
       dictionary; `browser/inline/HoleOnceSibling*Live`);
    2. the lowering names the hole (`inline`: one that the root reaches through elements and
       fragments alone, in a root with no `let`).
    *The argument.* A later reader of the old name is a holder that observes the cell as it was
    before the write. The function's own later reads of it are judged by §5 as before (a read of an
    old name after the write); the only other reader that the markup stood for is an evaluation of
    the hole from the values it read, which the lowering rules out. A write by another value of the
    function, before or after, reads the cell through a name of its own, which §5 judges. *Before,
    `<section>{helper (List.push xs 2)}</section>` in an arm held `xs`, and the push was refused as
    read again where the markup is read; and a hole that called a helper which writes its argument
    held the argument (`browser/inline/TotalCallBranchOwnership`).*
    *Amended 2026-12-30 (#3386): a method call is a call here.* A dot-call or an operator's method
    call (`d.insert "b" 2`, `xs.push 2`) is "a call that is not pure and total for certain" exactly
    when the lowering's own answer says its callee is not (`Dispatch.methodCallTotal`, which
    `Lower.instSafe` reads too). Before, `Enforce.notTotalCalls` listed `call` instructions alone, so
    a writer by dot-call in an arm counted as an eager read of its receiver, and was refused where
    the same writer by name was accepted (`browser/inline/DotCallWriterInArm`).
    *Amended 2026-12-31 (#3430): the scrutinee is no sibling.* Fact 1's "other operand" of an `if`
    or a `case` is an operand other than the arm and the scrutinee (an `if`'s condition):
    `siblingsReadEagerly` does not walk the scrutinee. *The argument:* a run of the hole evaluates
    the scrutinee once, before it chooses the arm (`language.md` §6, *Evaluation order*; a lowering
    that evaluates a hole once evaluates its branch's choice once in that evaluation, as `inline`
    does: the arm's index is kept, and each `when` reads the index, `browser-inline.md` §8.2), so
    its reads come before the arm's writes, and §5 judges them as reads before a write. An eager
    read of another arm is evaluated after the arm, and stays a sibling. Before, a total read of
    the receiver in the condition (`if Dict.size d > 1 then <b>{Dict.size (d.insert "k" 1)}</b>
    else …`) or in the scrutinee (`case d.get "a" of …`) refused the write in the arm
    (`browser/inline/CondReadsReceiver`; its live twin `CondReadsReceiverLive`, where the other arm
    reads the receiver too, stays refused).
    *Amended 2026-12-31 (#3453): the cells of a value, not the value.* What leaves the markup is
    each cell that a write of the evaluation names, not only a value all of whose cells are so
    written: a value the evaluation read of which some cells are written is held as a value of its
    other cells alone (`Frame.heldUnwritten`: a root whose entries alias its leaves less the written
    ones). A write names a leaf's cell where it is an atom of the leaf's root, entry and path, or of
    its root and entry read at a path above or below the leaf's where that entry names one cell
    (`Loc.Entry.single`; `Frame.writtenSince`): the write of `r.d` names the cell that the read of
    the whole record `r` holds at `d`'s entry. And a record update is a write "made at a call that is
    not pure and total for certain" (`Enforce.notTotalCalls`): the lowering never proves one pure
    and total (`Lower.instSafeMode`), so it evaluates one only in the arm that asks for it, once.
    *The argument* is the one above, cell by cell: a cell that the hole's own evaluation wrote is
    read in its old form by nothing but another evaluation of the hole, and every other cell of the
    value stays held. Before, a hole that read a record parameter `r` to write `r.d.insert "k" 1`,
    `List.push r.xs 1` or `{ r | n = … }` held all of `r`, its written field included, and the write
    was refused where the same write on a parameter `d` was accepted
    (`browser/inline/RecordFieldArmWriter`; its live twin `RecordFieldArmWriterLive`, where the
    written field is read again after the write, stays refused). The paragraph above is amended so:
    "a value … of which every cell is a cell that a write of that evaluation names" now reads "each
    cell of a value … that a write of that evaluation names". A hole that reads `r` only for one
    field still holds all of `r` but its own writes: so where one hole writes `r.d` and a later hole
    of the same markup reads `r` for `r.xs`, the later hole holds `r.d` and the first write is
    refused. That is a precision limit, not this rule's: a read of a field is held as a read of its
    record.
    *Amended again 2026-12-31 (#3459): a field is held as a field.* In a hole, a chain of field
    reads of a local (`r.xs`, `r.q.zs`) holds the slot of each field it reads and the value it
    reads, not the whole local (`evalInner .field_access`, `Frame.slotPart`: a root whose one entry
    is the slot's run of the record's leaves, as `heldUnwritten` makes one). *The argument:* a
    lowering that evaluates the hole again reads, of the local, the slots of that chain and what
    they hold, and nothing else; a write of any of them is still a write of a held cell. And an
    operand beside an arm whose eager read is such a chain of a bound local of the frame no longer
    makes the markup's holes read as evaluated many times: the cells that chain reads (the slot of
    each field and the leaves of the value, from the local's value where the markup is reached) are
    kept out of what a write drops, at every hole whose evaluation the operand is part of, until
    that hole ends (`Frame.sib_atoms`, `noteSibChain`, `dropsAtom`). *The argument:* the eager read
    can come after the arm's writes, and it reads those cells and no other, so a write of any other
    cell is read in its old form by nothing but another evaluation of the hole; a write of one of
    those cells stays held and is refused where the markup is read. A read of a whole local beside
    an arm, or of one that is not the frame's own bound local, still answers as before. So a later
    hole that reads `r.xs`, or an arm not taken that reads `Dict.size r.d`, no longer refuses an
    earlier write of `r.d` or of `r.xs` (`browser/inline/RecordFieldLaterRead`); a later hole that
    reads the written field or hands all of `r` to a helper, an arm not taken that reads the field
    the arm writes, and a later read of `r.xs` after an in-place update of its slot stay refused
    (`browser/inline/RecordFieldLaterReadLive`). The last sentence of the amendment above no longer
    holds.

    *The argument.* The runtime is a holder that the walk does not follow, and it does two things
    with markup: it reads the values the markup holds while it renders, and it calls code the markup
    gives it. The first is covered by the markup holding every value its holes can read until it is
    rendered, and by the platform rule after that. The second is a call: the callee's contract says
    what it keeps of its arguments, and the arguments are the items the runtime takes out of the
    markup's values. So each such call is applied, and the theorem of §5 holds with the runtime's
    calls as calls. *Research report 121 §4.3–§4.4, report 122 §3.3: the text counted what markup
    holds and what escapes, and left out that the runtime calls rows, keys and `Show` bodies with
    items; a row that put its item in an event's message, or a key function that put it in a `Ref`,
    kept a list the entry called `own`. A closure made in a hole was not held, because its captures
    were read through `capSlot`, not as locals.*
13. **The entry** (`entryCall`, `fnMembers`, `Mod.entryShape`, `freshOwn`, `paramOwn`, `handsOn`): the
    runtime holds the model and the record's functions, and calls each function of the record with
    the model or with what it makes; a location of the model is `update`'s own only where a positive
    fact names its one holder, the model, at every place the model comes from.

    **Every function of the record is accounted for by a contract.** The value of a field is a known
    function, or a `join` of known functions, each of which is applied as that field (`fnMembers`).
    A field whose value has no known code — the answer of a call, a field of a top-level record,
    `Maybe.withDefault`, a function value that no rule names — is the default: it can write nothing
    (`flowTop` refuses that), and it can keep each thing the runtime hands it, so **no location of
    the model is `own`**. So is a field the entry's type does not name, a record that is not written
    at the call, and an entry with no producer that is handed no model (the runtime then makes the
    first model). A constructor whose answer holds no cell is the one function value of no object,
    and keeps nothing.

    **Where each function has the model is read off the entry's declared type** (`Mod.entryShape`,
    the `entry` parameter's record type in the platform's source), never guessed from locations. The
    model is the type variable of `update`'s last parameter. A field whose answer type is that
    variable answers the model; one whose answer is a tuple with that variable at item *k*
    (`model × Cmd msg`) has the model at *k*; a parameter that is that variable is the model
    parameter. A field that names the variable in any other way (inside a list, twice) has no fact,
    and no location is `own`. A field whose answer has the model is a **producer** (`init`, `update`,
    `settle`); every other function field is a **consumer** (`view`, `subscriptions`,
    `onUrlRequest`, …).

    A location is `own` (the largest solution, from `own` everywhere, taking away) only where each
    source of it, at the model's place in the answer of each value of each producer, is
    - a cell that the producer made, whose site has no escape bit, is at no other location of the
      answer (another model location, a command, the rest of a pair) and is in no supply to a function
      (`freshOwn`, as rule 8); or
    - a location of the producer's own model parameter that is `own` in its turn, that the producer
      did not let escape, answers at no other location and hands to no function (`paramOwn`).

    **One value of the answer at a time** (research report 159, #2550). "At no other location" is a
    fact of one run: a run answers one value of the producer's join, and the producer's contract says,
    where it is not `nonlinear`, that no cell of a parameter is at two locations of any one of them
    (§4.4, *One value of a join at a time*). So where the contract is not `nonlinear`, a location the
    producer answers at two locations in two arms (`Swap → { m | w = m.w2, w2 = m.w }`, `Bump → { m |
    w = … }`) is at one of them in each run, and the other is no holder of it; where it is, every
    other location that holds it is another holder, as before. *Before, a field swap in one arm of
    `update` took every record of the swap out of `own`, and every later write of them was refused
    (`browser/tea/EntrySwapArms`; the live twin, an arm that answers `w` at both places, is
    `browser/tea/EntrySwapShared`).*

    **What a consumer keeps is taken away before the taking away** (the second review of research report 159).
    A location a consumer keeps (`view`, a subscription) is not `own`, and a location that a producer
    answers from it needs it: so the consumers are read first, and their locations start the work list of
    the taking away with the others (`entryCall`). Before, they were taken away after it, and a location
    that needed one stayed `own`; the test of "no other location" hid it, until it was read one value at a
    time: `Keep model.w` in a message of `view`, then `Swap`, then a write of `w2` in place
    (`browser/tea/EntrySwapKept`).

    Every other source has another holder or no fact, and is not `own`: a top-level value
    (`outside`), the answer of a function, a capture (the record holds it for as long as the program
    runs), the `Host`, and **the message**.

    **Every comparison of a model location with a location of a function's contract goes through the
    call map** (`locsMeet`, §4.1). The contract's layouts are those of the function's declared type,
    which can be wider than the model's: a type variable, or `{ r | n : Int }`, whose row holds the
    model's `items`. The sources of a model location in a producer's answer are the sources of every
    entry of the answer that can hold a cell of it, as at a call (rule 2): a wide entry holds each cell
    below it or in its row, so each of its sources is one of the location's. A parameter source names
    every model location that its entry meets, and each must be `own`. The consumers keep what they
    write, let escape, hand to a function, or (except a `view`) answer; every model location that a
    location they keep meets is not `own`. A write by a producer is accepted only where every model
    location that the written location meets is `own`. The runtime hands a function parameter of a
    function of the record the default (rule 2, `defaultParams`). A `view` (a function of the record
    whose answer is the build's markup type, or a record or tuple with markup in it,
    `Check.Mod.isView`) does not keep what its answer holds: the runtime renders the answer before it
    runs `update` again (rule 12, `boundary.md` §9.4.8). **The message is never `own`**, except where *A message a command builds*, below, holds: a handler of
    the rendered markup keeps its message until the next render and can send it twice, a message can
    hold a top-level value, and the runtime's commands, subscriptions and platform events make
    messages that no rule of the checker follows; a `send` written in the program is checked where it
    is written (`callParam`), but it is one source among these. So a send asks nothing of the sender: its
    line is accepted, on the entry rule where the cells are not the sender's own, and the test of its cells
    says only whether the function is handed the message `free` (`finishDemands`). What the sender hands
    `send` escapes where the function goes to the runtime's default (rule 2, `defaultParams`), and a
    function that writes a cell after it sent it is refused there (`Fn.rewrites`). *Research report 143:
    a send of a list the sender did not own was a refusal, so each of Conduit's commands that sends a
    loaded feed stopped every write of its module, though no write rested on the message.* A function that is not a producer
    handed the model and writes a parameter is refused: the runtime hands it a value it does not own.
    The record's functions escape; the program's value is `unknown` over the record. *Amended
    2026-11-26 (#2695):* each known function of the record meets the default use, as any function
    value the walk loses does (`flowCode`, with `Use.entry`): the runtime holds it and runs it
    where the walk does not follow, on whatever fiber calls into the program (`send` runs `update`
    and the render), which can be masked or lent. So what it captured has another holder, a write of
    the contents of a cell it captured is refused, and so is a function whose contract has `hosts`
    (§13 item 12 (d), *Up*; *The ways in, from the code*, item 12). Only what it writes of its own
    parameters is not judged there: the rows above judge that. Before, the record's functions got
    only `flowCaptures` and `defaultParams`: an `update` that forked a hosting fiber, and an
    `update` that wrote the contents of a cell `main` made and a command had read, were wholly
    accepted and trapped (code reader CR9's `e_updstart`; the lane's reviewer's `capw`).

    **A call the protocol does not judge** (*amended 2026-12-25*, #3190, #3189). The rows above
    are applied only at a call that names a row of one parameter with its one argument
    (`Frame.entryCall`). Every other call of an `entry` row reads the row's contract, as a call of
    any worded row does: a call through a function value (`apply Ep.keep r`, `List.map rs
    Ep.keep`, a record's field, a partial application `Ep.keep2 _ 0`), and a call of a row of more
    than one parameter. In that contract the record **escapes** at each of its locations
    (`Check.wordedContract`): the runtime keeps it, and the runtime is code that the checker does
    not see. So what the record's functions captured has another holder after the call, and a later
    write of it is refused, as at a call the protocol judges. The functions themselves meet the
    `top` use where they went into the record, as any function held in a value does (rule 2), so
    one that writes its parameter is refused there. The bit changes no fact that the row's own word
    check compares: that check does not compare parameter 0 of an `entry` row (`skip0`, rule 10,
    *an `entry` row*). The bit is not the word `unknown`, which would also put the record in the
    result and make the row's result described, and so change what the check compares against the
    result. *Before, the record was read as borrowed at such a call, so its functions' captures had
    no other holder: `apply Ep.keep { init = λ⊤ → xs, … }` followed by `List.push xs 9` printed `4
    4`, where the answer is `3 4`, and so did a row of two parameters whose beni body hands its
    record to a `foreign` entry row (`build/bad/EntryRowThroughValue`; the accepted twin
    `run/EntryRowThroughValue`). No shipped platform reached it: `browser-inline`'s lowering refuses
    an entry row used as a value, and `browser` and `browser-tea` copy every list and record.*

    **A program record bound to a name** (*amended 2027-01-01*, #3211, #870;
    `Check.Mod.entryRecordOf`, `Frame.walkEntryRecord`). A declaration whose body is a record
    literal is the entry's record where it is made when the module reads it once, and that read
    is the one argument of a call of an `entry` row of one parameter, in a parameterless
    initializer outside any lambda: as the value itself (`prog = { init = …, update = update, … }`,
    `main = Tea.sandbox prog`) or as the callee of the call that is the argument (`app _ = { … }`,
    `main = Tea.sandbox (app ⊤)`). The declaration is no `pub` value, so no other module, no host
    and no dispatch can read it. Its walk judges the literal as the rows above judge a record
    written at the entry's call (`entryCall`), in the declaration's own frame, and its value is
    the entry's: no claim, over what the record holds. The call that reads it is a call whose
    record is not written at the call, as before: it adds no fact and judges nothing. *The
    argument:* the record object that the declaration's body makes is, at run time, the one the
    runtime is handed; nothing else reads it, so each of its functions runs only where the runtime
    runs it, which is what the rows above assume of a literal. Making it earlier than the call
    changes nothing, since no code between reads it. A parameter of the helper that a function of
    the record captures is a capture, which the rows never make `own`, and it escapes at the entry,
    so the helper's contract lets its argument escape. Before, each function of such a record met
    the default use where it went into the record, and one that writes its parameter was refused
    (`browser/inline/ProgramRecordNamed`, `writes/B3HelperRecord`; the live
    twin, whose `init` answers a top-level list that `view` reads, is
    `browser/inline/ProgramRecordNamedLive`). A record read twice, a record update of one
    (`{ prog | view = view }`) and a record a helper builds in any other form than a literal body
    are read as before.

    *Amended 2027-01-01 (#3211): a record alias's constructor* (`Check.Mod.entryFields`,
    `isRecordAliasCall`). A call of a record alias's constructor with all its arguments builds the
    record its literal stands for (backend.md §4), its `k`-th argument the alias's `k`-th field. So
    it is a record written at the entry's call, as a literal is, where it is the argument
    (`Tea.sandbox (App init update view)`) and where it is the body of a declaration read as above
    (`prog = App init update view`). The rows judge its fields by their names, as a literal's. Before,
    such a call was no record the entry knew: each function met the default use, and `update` was
    refused (`writes/ProgramRecordAliasCtor`, `ProgramRecordAliasCtorArg`; the live twin, whose
    `init` answers a top-level list that `view` reads, `writes/ProgramRecordAliasCtorLive`). A record
    update of a bound record (`{ prog | view = view }`) is still read as before: its fields are
    walked in two frames, and the rows judge one record's functions together.

    *The argument.* "No other holder" of a model location is a universal statement over every
    function the runtime calls with the model and every function that makes it. It is derived only
    from a contract of each, read at the place the declared type gives; a function with no contract,
    or a place no type gives, leaves the statement without a ground, so it does not hold. Each of
    those contracts names its locations by the function's own type, so the statement is read at every
    location of the contract that can share a cell with the model location: a comparison that fails for
    any reason but "apart" (a label path that a row or a type variable changes) leaves it without a
    ground too. *Research report 124 F1: a view, a subscription body, an `update` or a `settle` over
    `{ r | n : Int }` kept the model, and the entry read the row's location as no model location.*
    *Report 118
    §4.1–§4.4: the text took a new list of `init` as `own` without its escape bit, compared two
    locations of the answer only for a parameter source of `update`, did not read the escape of a
    model location that `update` answers, and made the message `own` where every model location was.
    Research report 121 §4.1–§4.2 and report 122 §3.1–§3.2, §3.4: a field with no known code was
    dropped (neither producer nor consumer), and whether an answer was the model or a pair was guessed
    from its locations, so a tuple model was read at the wrong place.*
    **A message a command builds** (*the owner's decision, 2026-11-27, #2657*: "a message whose
    constructor is only ever built inside the program's own commands counts as `update`'s own").
    The platform's fact: the runtime hands each message that a command's body sends (its `send`, the
    word `sender`) to `update` once, and keeps none of it after `update` returns (`Inline.commands`,
    `boundary.md` §9.8.4); a platform makes a message only by calling a function the program handed
    it, or by handing on a message the program made. So where no construction of a constructor `C`
    can reach the runtime except through such a send, and nothing but that send holds what it sends,
    a location of the message at `C` is `update`'s own (`Mod.cmdBuilt`, `Frame.msgOwn`): a list, or a
    record's field slot, which a record update writes in place (§11). *Amended 2026-12-08:* before, only
    a list was, so a list of records that a command built and `update` stored in the model was not
    the model's own at its rows' slots, and a write of the list or a row in place was refused. Each of
    these is a positive fact, and where one does not hold the message is not `own`, as before:

    1. `update`'s field is a declaration of the entry's module, and its message parameter's type
       `T` is a type of that module with no type parameter; **and no module of the build imports
       the entry's module, and the build is not `--library` for it** (`Options.imported`,
       `Options.library`, `Frame.msgOwn`). Every other module of the program is then one that the
       entry's module imports, directly or not, and none imports it back: no other module can name
       `T`'s constructors, build `T` or decode into it, call `update`, or hand the entry's module a
       function — a subscription, a `view` or a handler, a function that `Cmd.map`, `Sub.map` or
       `Html.map` is handed, a function the model holds — that builds a message or is handed one.
       Each function value of the entry's module is then its own code, read by fact 4, or a value
       of a module it imports, whose `keeps_messages` fact 4 reads; and host JavaScript, which a
       `--library` build lets call what the module exports with functions of its own, calls
       nothing. Whether a module is imported is a fact of the build's module graph and of no
       source of the module, so it is a term of the module's key (§7.1 item 2). *Amended 2026-12-23
       (#2719):* the entry's module is a module of the root package, so a module of core or of a
       platform reads as imported (`Graph.readsAsImported`): the fact does not hold for it, and its
       key is the same in each build that holds it (§7.1, *The checked core*). *Amended
       2026-12-10 (#2863):* before, the fact read "one that imports the entry's module is not
       imported by it" as if no module imported it. `App` built the record in a `pub program`
       whose subscriptions were a parameter, `Main` imported `App` and passed
       `λ_ → App.Got model.a`, which no walk of `App` saw; `update` pushed onto the list (or
       wrote the record's field slot) in place while the model still held it
       (`browser/inline/ImportedEntrySubLive`, `ImportedEntryRecordLive`,
       `ImportedEntryKeeperLive`, `browser/tea/ImportedEntryViewLive`; code reader CR27).
       *Amended 2026-12-28 (#3283):* `update`'s field may also be a lambda of the entry's module that
       captured nothing, which is a declaration in all but its name (`Frame.msgOwn`).
    2. **Every construction of `C`** in the module (`Mod.cmdBuilt`) is one the walk saw as one of
       these, in each walk of its body (`Frame.noteCmdSite`):
       - `send (C a…)`: the whole argument of a call of the function's own parameter of sender
         type, whose demands all hold on the function's own ground (`fresh` or `call`): the
         function made each cell that a write can edit, and does not read it again; and no cell of the
         message is at two of its locations (`Pair xs xs`, `Tup ( xs, xs )`, a record `Pair r r`, whose field
         slots count as one object), which the demands, each of one
         location, do not see; and every cell it asks for is one this function made, never an answer of a
         function parameter (`send (Items (mk ⊤))`), which a demand reads as the function's own (both the review
         of this rule).
         *Amended 2026-12-13 (#2985):* a send asks this of every location of the message that a write
         of `update` can edit in place, a record's field slot as a list (`Frame.callDraft`,
         `supplyAtomsSend`): each slot's cells must be ones this function made, and they are kept for
         the test at publication (`sendsBuilt`), as a list's are. The demand of the slots is a send's, so
         "a message of no cell asked for" is one that holds no cell a write of `update` can edit.
         Before, the slots were handed on unasked (§11 item 6, whose premise the amendment of
         2026-12-08 above withdrew), and a message whose only cells were slots was given up with no
         test: `send (Got model.r)`, `send (Got base)` of a top-level record, and `send (Got
         [ model.r ])` made the record `update`'s own, and `update`'s `{ x | n = … }` wrote it in
         place while the model or the top-level value still read it (`browser/inline/SendModelRecordLive`,
         `SendTopRecordLive`, `SendModelRowLive`; code reader CR42). The same test refuses a record
         that a second message, the model's cell or a shallow copy of the model's list still holds
         (`SendRecordTwiceLive`, `SendStoredRecordLive`, `SendCopiedRowsLive`).
         *Amended 2026-12-28 (#2987), one location at a time:* where the sender's parameter has the
         message's own type, each entry of its layout is a location of the message, and the send asks
         this of each one by a demand of its own, as it did, asked again at publication (`sendsBuilt`).
         Where one location's cells are not ones this function made and let go nowhere (`base`, a
         top-level record, at `Loaded ys base`), or its demand is refused or rests on the function's
         parameters, the construction is given up at that location and not at the others (`Demand.send_loc`,
         `Frame.noteSendBad`, `Mod.cmd_bad`), as the work below gives one up: a location of the message
         below `C` is `update`'s own only where no such location is at it, below it or above it. Each
         path is now an argument of `C`, then the labels below it (`Mod.builtAt`, own block v19), so the
         rule holds at any argument of a constructor of more arguments. A cell at two locations of the
         message gives the construction up at the two and not at the others. A location is a list, a type
         variable, a function value (what it captured), a foreign value, or a record (its field
         slots stand for it); a cell's handle is not one, because its contents have locations of their
         own. Before this amendment, a function value of a message was never compared
         (`browser/inline/SendClosureBesideLive`). Also, a walk that gave up, a location of a deep level,
         and a sender's parameter that is a type variable (which stands for all of the message) still
         give up all of it. A cell at another location cannot be one at this one: this one's cells are
         new in this function and let go nowhere, and a cell that another location holds is one that
         the function let go (an escape) or one at two locations of the message (the test of two
         locations above). A body walked once for each of its uses notes each path once. Before, one such location gave up every location of `C`: Conduit's
         `Home` and `Profile` sent a feed whose `session` field the command captured, so the loaded
         articles in the same record were not `update`'s own; and each loaded article held the session's
         credentials, which the session held too, so the message had one cell at two locations
         (`browser/inline/SendSlotNotOwn`, `SendSharedBeside`; the live twins `SendSlotNotOwnLive`,
         whose other location is a list of the model that `update` pushes onto, and
         `SendSharedBesideLive`, which writes the record at two locations in place);
       - `C`, as an argument of a call of a declaration of a platform package (not core, not the
         program's), whose contract answers no answer of that function, hands it to no other
         function parameter, and hands it, at each of its parameter's cells, only the answer of
         another function parameter, `free`; where each such function is, at this call, known code
         whose answer there is only cells it made and let go nowhere (`freshOwn`). `Cmd.task
         (λ⊤ → [ "first" ]) Response` is one: each run calls the work again.
         *Amended 2026-12-08 (#2840), one location at a time:* where the work answers, at some
         locations of its answer, a cell that is not one it made and let go nowhere (`outside`, a
         cell it let escape, a cell of a top-level value such as `Http.emptyBody`), and `C` takes
         that answer as its one argument, the construction is given up at every other location
         (`Frame.noteCmdWork`, `Mod.cmd_bad`): a location of the message below `C` is `update`'s
         own only where no such location is at it, below it or above it (`cmdBuilt`). Each cell
         at it is one the work made in that run and gave up, which a location that holds no cell
         of it does not change. Before, one such location took every location of `C` out of
         `own`: an `Http.request` whose answer can hold, below `Err`, the issues of a body built
         from a top-level value made the decoded list below `Ok` not `update`'s own.

       A constructor used in any other way (in `view`, in a subscription's or a handler's
       function, partly applied, inside a lambda the send is not the parameter of, in code the
       walk never reached) makes messages that no send gives up, and is not `C` of this rule.
       *Amended 2026-12-28 (#3284), a tagger:* two more constructions are given up.
       - `λa → C a…` handed where a bare `C` is (the tag of `Cmd.task`, at the same platform
         call and under the same test of the work): its contract does not let its parameter
         escape, write it, leave it in a cell or hand it to a function; its answer holds only that
         parameter, given up (`paramOwn`), or cells it made and let go nowhere (`freshOwn`); and it
         has no capture, whose value another holder has (`λ_ → Loaded model.items` stays refused,
         `browser/inline/CommandTaggedInPlaceLive`). Where the work gives up only some locations,
         those the lambda's answer holds the parameter's bad locations at are given up too
         (`Frame.noteTagger`).
       - **A wrapper**: a bare constructor `W` as a function value that hands what it is given
         to a constructor — the tag of `Cmd.map` or `Html.map`, or a value handed to a helper
         that does — is not `C` of this rule by itself (`cmdBuilt` answers `wraps`): it builds a
         message out of a message `U` another construction made. A location of the message at
         `W` is `update`'s own where its next label is a constructor argument of a type `U` with
         no type parameter, of the root package, whose location there is `own` by this same rule:
         each construction of `U`'s constructor is one of the two above, `U` has no decoder (fact
         3), no function keeps a `U` (fact 4) and the model does not name `U` (fact 5)
         (`Frame.msgBuilt`). A `U` that its module builds only in commands exists only fresh from a
         send, the runtime hands it on once, and `W` is a function the runtime calls with it. Where
         `U` is a type of another module, its module publishes the facts (`Published.msg_ctors`,
         one entry per constructor of each such type with the sites' bad paths; `msg_kept`, the
         types a function of the module or of a module it imports keeps; `msg_made`, the types a
         derived codec or a schema of either can make; `msg_decodes`, that one of them decodes a
         value of an unknown type), and the entry's module reads them (`Frame.builtElsewhere`).
         A `U` of core or of a platform is never so. Before, a page's `Cmd.map (Page.load ⊤) ⊤
         GotPage` made no location of `GotPage` `update`'s own, and each write of a page's
         `update` on a message of its own was refused (`browser/inline/CommandTaggedInPlace`).
    3. **No decoder in the module**: no derived codec and no schema declaration, which make a
       message that no construction made.
       *Amended 2026-12-28 (#3284):* a schema declaration no longer counts (`Mod.ctorSites`). It makes
       values of the types it declares itself, whose constructors are its own, so `U` declared by a
       schema has no fact; and of what its `via` conversions answer, code whose constructions are read
       like any other. It makes no value of a `type`. A derived codec still counts. Before,
       Conduit's `Api` schemas made no location of any message `update`'s own.
    4. **No function of the program keeps a message** (`Mod.keepsMessages`, published by each
       module for those it imports, `Contract.Published.keeps_messages`): every lambda, and every
       declaration used as a value, whose parameter's type can hold a message — it names `T`, any
       type of the program, or a type variable, outside a function's parameter — has a contract,
       and that contract lets no such parameter location escape, hands it to no function and
       leaves it in no cell. A platform hands a command's messages to the program's functions
       there (`Cmd.map`'s function, a sender the program made), and one that kept a message could
       send it again. *Amended 2026-12-08:* a lambda's parameters are read, not its captures, which
       its contract counts after them: what it captured is a value of the function that made it,
       whose own contract says whether it kept it, and no platform hands it. Before, a lambda that
       captured anything counted as a keeper, so a command's work that captured a field of its
       argument (`save todo = Cmd.task (λ⊤ → … todo.id …) Changed`) stopped the rule for the whole
       module: the todo example's page, ported to `browser-inline`, was refused its push onto a
       list its `Loaded` message carries.
       *Amended 2026-12-28 (#3284):* the row and key functions of a `For` or a `Show` are not read:
       the markup runtime hands them an item of a list, or the value in a `Just`, that the markup
       holds, a value of the program, and the walk applies them there as at a call site (rule 12);
       no platform hands them a message. Before, a generic row (`λ( label, active, clicked ) → …`
       of Conduit's `Feed.viewTabs`, whose `clicked` the row's handler keeps) made every module
       that imported its module keep messages.
       *Amended again the same day (#3284):* nor is `update` itself (`Mod.KeptSkip`): fact 6 reads its
       message parameter one location at a time, so a location it keeps is not its own, and the
       others are. Before, Conduit's `update`, which hands a page's message to the page's `update`,
       counted as a function that keeps messages, and no location of any message was `own`.
    5. **The model's type does not name `T`** outside a function's parameter: a model that holds a
       message hands it to `view`, whose handler sends it again.
    6. **`update` gives the location up**: its contract does not let it escape, leaves it in no
       cell, hands it to no function, answers it only at the model's item of the answer, and, where
       the contract is `nonlinear`, at one location there (`paramOwn`).

    So a send in a command asks what it always did (`callParam`), and its line is accepted as
    before; what changes is that a write of `update` that rests on the message, and a model
    location answered from it, are `own` where the six facts hold. *Before, the message was never
    `own`, and `browser/inline/OwnedCommandSend` and the four `Conduit*Errors` pages were refused.*

    **What the runtime hands** (*added 2026-12-28, #3283*; `Lowering.hands_own`, `Mod.handsOwn`,
    `boundary.md` §9.4.8, *What a program hook hands*). The runtime calls `init`, and a function such
    as `onUrlChange`, with values of its own. Where the build's lowering names the field, it makes
    each argument for that one call and keeps nothing of it after the call returns, and the message
    such a field answers goes to `update` once. So each such argument is the function's own (no
    refusal "the runtime calls `init` with a value that the function does not own"), and a bare
    constructor, or a tagger as in fact 2, at such a field is a construction that gives its message
    up, as a send's is. The other facts are asked as before: `update` must give the location up
    (fact 6); a model location that `init` answers from such an argument, given up there (`paramOwn`),
    is `own` as one it made, but not one it answers from a capture, which comes after the parameters
    in a lambda's contract and which the record holds for ever (`build/bad/inline/OwnershipInitCaptured*`);
    and a function that keeps what it is handed still holds it (a write of a `Url` that `init` also
    puts in the model twice is refused, `browser/inline/ApplicationUrlKeptLive`). The `inline`
    lowering names `init` and `onUrlChange`: a prerendered or hydrating mount compares the page's
    address after the first render with a `Url` of its own, made apart from `init`'s, and
    `onUrlChange` is subscribed under a key of its own (`Navigation.hookUrlChange`), since the
    declarations of one key share one listener and one `Url` (`browser-inline.md` §10;
    `browser/inline/ApplicationUrlTwoListeners`). Before, no argument was the function's own, and an application's
    `init` or `update` that wrote its `Url` in place (`{ url | query = Nothing }`) was refused
    (`browser/inline/ApplicationUrlInPlace`).
14. **Calls into the program that no walked body makes** (`Check.walkSchema`, `Check.walkExports`,
    `Check.checkCovered`). The theorem of §5 needs every call of the program's code to be applied by a
    rule. Code that is not a walked body of the program calls it in the places below, and only there.
    The list is read off the backend — every edge and root of `js/Reach.zig` that reaches a declaration
    of the program, and every call that `js/Lower.zig`, `js/SchemaLower.zig` and the markup lowerings
    emit that is not the lowering of a call in a body — and not written from memory. Research report 129
    §2 gives the evidence for each row.

    | Caller | What it calls, and with what | Rule |
    |---|---|---|
    | the program's own body | a function, with the arguments written | rule 2 |
    | a function of `core/` or a platform, walked or worded, or a `foreign` (a callback of `List.map`, `Ref.update`, `Task`, `Cmd`, `Sub`, `Io`, `Hosted`, `Browser.Worker.program`, a Cloudflare `Worker.program`) | the function it was handed, with what its contract says | rules 2 and 8 (the contract, or the default where it loses it), rule 10 (words; no word is unknown code) |
    | the markup runtime | a `For`'s row and key function and a `Show`'s body and key function, with items of the markup's values | rule 12: applied as at a call site |
    | the markup runtime | an event's handler, `Html.map`'s function, a component's function (the module's `view`), with an event, a message or the props | rule 12: each is a value at an item of markup, so it goes to the `top` use (rule 8) and writes nothing; the props and what the handlers capture escape, but for a handler the lowering reads at the event, which is applied there as a call whose message escapes (*A handler read at the event*) |
    | the markup runtime | a top-level function in a hole (a helper, `language.md` §11.6), re-made where it renders | rule 12: the markup holds what the call is handed |
    | the entry's runtime | each function of the entry's record, with the model, a message or what it makes | rule 13 |
    | derived `eq` and `compare`, `==` and `<`, a method call, return-type dispatch, `where` evidence, `core/`'s derived JavaScript (`listEq` calls the element's comparator) | the methods the dispatch table names, with the operands or their parts | rule 11 |
    | the compiled workers of a `schema` (`S.print`, `S.parse`, `S.encode`, `S.decode`, `S.read`, `S.write`, `S.valid`, the description) and `S.schema`, which `core/Schema`'s runners run; the workers of every schema that names it; a derived codec that names it | each function of a `via` conversion, with a part of the value the worker was handed, or with a new value the worker made | **this rule**, below |
    | a derived codec | the `codec` value that the type's module declares, by name, with `⊤` | rule 2 for its body: it is a declaration of the program, walked; the functions in the codec it answers went to the `top` use where the codec was made (rule 8, through `Schema.conversion`) |
    | host JavaScript, in a `--library` build | each value that the root package exports (`Reach.collectRoots`: `pub` values, the entry declaration, the members of a `pub schema`, the derived rows of its types), with values it may still hold | **this rule**, below |
    | the module loader | each top-level constant, with nothing | §7: its body is walked; its value is `outside` (§3.1) |
    | the entry file | `main`'s value, handed to the platform's `run` (and its `exports`, `"exports": "program"`) | rule 2 or 10: `main`'s value went to the platform function it was handed to |
    | a lowering that rewrites the program: the `browser-inline` program hook (the record is never built; its parts are inlined into the mount), a function's suspendable twin (its rest is a continuation), a helper re-made at render | the same functions, with the same values, in the order `language.md` §6 gives | the rule of the call it rewrites. The checker trusts each lowering to keep the program's calls and their order, as it trusts the platform rule of §6.12 |
    | a lowering that keeps a value of the program beyond the call that made it, and reads it at a later call: the `dom` root's `let`s (`backend.md` §15.4, *The `let` rule*), in a `view`, a helper's root or a component's | the code that reads the kept value, at a later call, with the value an earlier call made | **the value escapes where it is made** (§5.3, rule 12): the lowering says what it keeps (`Lowering.keeps_let`), below |

    **A schema's `via`.** A `via` conversion is evaluated once, where the module loads, and the schema's
    compiled workers and its `S.schema` value hold it for as long as the program runs. They call its
    functions at any time, any number of times: a print or encode worker with a part of the value the
    program handed the worker, which the program can still hold; a parse or decode worker with a value it
    made. So the conversion is a **value in the default location**: the expression of each `via` is walked
    in a frame of the schema declaration (`walkSchema`), its value goes where no contract follows it, so
    each function in it goes to the `top` use (`mention`, rule 8) and each cell it holds escapes. A
    function at `top` that writes its parameter is refused (`writesOwn`), at the `via`. The program's call
    of a worker is a call of code that the walk does not follow (a schema member is `outside`, §3.1, and
    has no contract): each argument escapes there (§3.2). *Invariant: a function that a compiled worker
    calls writes nothing it is handed, and whatever it keeps escaped where the program handed it to the
    worker.* This holds wherever the worker is called from: another schema's worker, a derived codec,
    `core/Schema`'s runners through `S.schema`. A conversion that is a top-level value (`via conv`) is
    walked as a declaration, and `Schema.conversion` loses its functions, so they went to `top` there.
    The default costs precision: a print whose value nothing reads after is refused, and a parse worker's
    value is new, so its conversion could write it (research report 129 §9).

    **What a decoding run answers** (*added 2026-11-27, #2657*; `schema.md` §6, *What a run answers,
    for ownership*). A run of `core/Schema` or `Json` reaches its worker through JavaScript
    (`compiledRun`, `Js.apply`), so its walked contract answers what JavaScript hands back: `outside`,
    the input at every location, the issues' cells. For the runs below, the backend writes the
    decoding worker of a statically known definition, and what that worker answers is a fact of the
    code it emits (`js/SchemaLower.zig`'s workers, `core/Schema`'s shape readers): **every record,
    list, tuple and constructor with a payload that it answers is an object it made in that run**
    (`{ … }`, `[]` filled with `push`, `{ $: tag, a: payload }`), each at one place of the answer; a
    primitive and a nullary constructor's constant hold no cell; and a `Value` is the input's own
    object, or a part of it, as it was handed (`v["key"]`). It never answers an object of a former
    run, and never the host's array (`schema.md` §6, *Lists are arrays*: an array the caller handed
    in as a host value is never adopted). The runs (`Mod.decodingRun`), each named directly at the
    call, not through an alias:
    - `Json.decode`, `decodeWith` and `decodeValue` whose `where a.codec` evidence at the call is a
      derived codec with no argument (`Dispatch` term `codec`): the backend writes the codec's
      worker, or its shape (`SchemaValid.sites`, `Schema.compiledRun`);
    - `Schema.read`, `readWith`, `parse` and `parseWith` whose schema argument is written at the
      call as `S.schema ⊤` of a declaration (`SchemaValid.schemaRoot`).

    and only where the definition, closed over every declaration and derived codec it names, has
    no parameter, no `via`, no check and no module `codec` (`SchemaGraph.buildsFresh`): a `via`'s
    function answers what it likes (a capture, a top-level value), a check's function is handed
    the value the worker built and can keep it, and a module's `codec` is a runtime builder's,
    whose adapters no walk follows. At such a call the contract is the walked one with its answer
    read at the call's own result type (`Frame.decodedContract`): each location below `Ok` that is
    a list or a record's slot holds a new cell of a site of its own, at no escape, apart from every
    other; each wide location below `Ok` (a `Value`) holds the run's input, its last argument, or a
    new cell where the input holds none (`parse`'s text: `JSON.parse` made the objects); every
    location below `Err` holds every source of the walked answer. No location of the answer is a
    cast's, and no object of it was there before the call. So a value decoded into the model is
    the model's own (rule 13, `freshOwn`), and a write of it runs in place. *Before, the answer
    was the walked one, `outside` at every location, and each loader page of `browser-inline`
    whose route decodes its slice (`browser/inline/CaseLoader`, `NestedStableLoad`,
    `PartialRoutes`, `ResearchS3`, `ShapeLoader`, `SnapshotFromTable`, `TickFresh`,
    `TickInPlace`, `ValidatedLoader`) had every later write of the slice refused at the entry.*
    This is the second fact the checker reads by a name (rule 11): the fact is of the code the
    build writes for the call, which no word of a row can say (`fresh` names one site for every
    location, and none says that a `Value` is the input).

    **A schema value that decodes to new cells** (*added 2026-12-08, #2840*; `Frame.freshSchema`,
    `Contract.fresh_schema`). A run named above (`Schema.read`, `readWith`, `parse`, `parseWith`)
    whose schema is not written at the call as `S.schema ⊤` is a decoding run of the same kind where
    the schema value is one of these, each a positive fact of how the value was made, named directly
    and not through an alias:
    - `S.schema ⊤` of a declaration that builds what it answers (`buildsFresh`, above);
    - `Schema.string`, `bool`, `int`, `float`, `finiteFloat`, `null` and `value`, core's primitives,
      whose worker (`prim`) answers the value it read, which holds no cell, `null`, `Null`, or for
      `value` the input or a part of it as it was handed (a wide location, above);
    - `Schema.list s`, `Schema.nullable s` or `Schema.erased s` of such a value `s`: `listWorker`
      pushes the child's answers into an array it made in that run (`Js.array []`),
      `nullableWorker` answers `null`, `Null` or a new `NonNull` of the child's answer, and `erased`
      runs its source's workers;
    - a top-level value whose body is such a value (`Contract.fresh_schema`, which the module
      publishes with the declaration's contract), and a local bound to one.

    Every other schema value has no fact, and its runs answer the walked contract: a `via`
    (`Schema.converted`: a conversion's function answers what it likes), a record's mappings and a
    variant's injections (functions of the program), a check, a field's default, the builder of
    `Schema.recursive`, a derived codec (`derived`, `structural`), and a value the walk did not see
    made (a field, a `case`, a cast, the answer of a call not named here). Each of those can answer
    a cell that something else holds.

    **A decoding run of a parameter's schema** (*added 2026-12-08, #2840*; `Src.decoded`,
    `RootKind.decoded`, `decodedAtom`, `paramDecodedContract`). Where the schema of such a run is a
    whole parameter or capture of the frame, the frame does not know it, and its caller does. At each
    location below `Ok` that is a list or a record's slot, or a wide one where the run's input holds no
    cell, and where each walked source is `outside`, a cell the run made and let escape, or a cell of
    the schema where the run lets every location of the schema escape, the run's answer is a cell of
    the root kind `decoded`, one per location, named by that parameter and a site of the frame. Each of
    those walked sources names a cell that no caller can write after the call, as `outside` does. In
    the frame a `decoded` cell is one the frame cannot write and does not own: the permission test of
    §5 refuses it, as it refuses `outside`, and no rule reads it as the frame's own. Its escapes are
    noted as a fresh cell's are. The frame's contract names it `decoded(a, k)`, with its escape bit: a
    new cell of site `k` where the value at parameter `a` decodes to new cells (above), and `outside`
    where it does not. A caller reads the source at its argument (`decodedAtom`): a value that decodes
    to new cells gives the new cell of the callee's site `k` at this call (`freshAtom`), with the
    escape bit; a whole parameter or capture of its own frame gives its own `decoded` cell of that
    parameter, and its contract passes the fact on; any other value gives `outside`. A closure that a
    callee answers keeps a captured schema of this kind as such (`Contract.cap_fresh_schema`).
    *Invariant: a `decoded` cell is a new cell only where a caller shows that the schema decodes to new
    cells; anywhere else no caller can write it.* So `Http.expectSchema s`, whose function runs
    `Schema.parse s text`, answers new cells to the command that made it with `Schema.list (Todo.schema
    ⊤)`, and `outside` where `s` is `Schema.converted …` (`run/DecodedParamSchema`,
    `browser/inline/HttpDecodedPush`; their live twins `DecodedParamSchemaLive`,
    `HttpDecodedPushLive`).

    **A `--library` build.** Host JavaScript calls each value that the root package exports, at any time,
    with values that it may still hold and read after. An exported function is a **function in the default
    location** (`walkExports`): it goes to the `top` use, so one that writes a parameter is refused. A
    constant that holds a function put it into its value where the value was made, which sent it to `top`
    (`mention`). A derived row reads; the declared methods it calls are `pub`, so they are exports too. A
    member of a `pub schema` runs the `via`s, which are in the default location already.

    **What a lowering keeps.** A lowering that evaluates a root's values itself can skip an evaluation:
    it keeps a value from one call of the enclosing function and reads it at a later one. The walk of the
    function sees the value made on each call, so such a value is a holder that the walk does not follow,
    and it is the lowering's to name. **The lowering tells the checker what it keeps**, through the
    markup interface it implements (`Lowering.keeps_let`, `boundary.md` §9.4.8, *What a lowering
    keeps*), and the checker reads each kept value as held by the root: it escapes where it is bound
    (`binding`). The facts come from the code that decides them, not from a list here:

    - the compiler finds the `let`s that a root may evaluate itself (`Root.lets`) with the analysis the
      emitter uses (`MarkupTree.build`, built again in the check, `Enforce.keptLets`, with every
      declaration of the module live and in every module, whatever its dispatch table says (a root made
      of a component call alone has no row there): a superset of what the emitter builds, and a root that the emitter
      does not group evaluates its `let`s in place, so the set is never smaller than what is kept);
    - the lowering says, of each, whether it keeps it (`keeps_let`). **The default is that it keeps every
      one**: a lowering that says nothing is read on the side that refuses. A lowering that does not
      `groups` evaluates no `let` of its own, and is not asked. The compiler hands the lowering, for
      each `let` of a root, the root's values that read it, directly or through a later `let`
      (`Tree.letReaders`, interface 1.50, *amended 2026-12-12*), with the analysis that moves the `let`
      into the root, and whether a root may be the markup of a program's `view` (`Tree.mayBeProgramView`),
      so a lowering can say which it keeps from the reads that decide it. The check asks it of a tree
      built as the emitter builds it, with the lowering's reading of a markup `let`
      (`named_markup_lets`, `markup_value_lets`), whose `let`s and readers are the ones the lowering
      decides from (`Enforce.keptByLowering`);
    - the compiler keeps, for a lowering that asks it to (`Context.programViewLetSlots`, interface
      1.49), a `let` of a program's `view` whose body is a branch in a slot of the mount, computed once
      per pass and read by every other binding entry of the pass (`browser-inline.md` §8.2, amended
      2026-12-11). Such a `let` is in no root. The checker reads as kept every `let` that binds a value
      at the top of the function written as the `view` field of a record that is the one argument of
      a call (a `.top` of the module or a lambda), whose body past its `let`s is no markup written in
      place, and whose value may have an effect or holds markup (`MarkupTree.viewLetSlots`, the
      superset of `Lower.directViewLetSlots`' choice, which a safe build checks at each slot), in a
      build whose lowering `groups` and targets 1.49 or later: a lowering written against an older
      interface cannot ask for the slots (*amended 2026-12-12, #2975*).

    The audit of every lowering of the tree, 2026-11-14 (research report 134 §3), its `inline` rows done again 2026-12-12 (#2975):

    | Lowering | What it keeps beyond the call that made it | What the checker knows |
    |---|---|---|
    | `dom` (`browser`, `browser-tea`) | a root's `let` in `d<k>`, made again only when a path it reads is not `===` the one it was made from; a `let` that reads a path whose value is not identity-safe (a list, or anything that holds one) is made again on every render, before it is read (`keepsLet`, checked against the emitted test in safe builds) | each kept `let` escapes where it is bound |
    | `dom` | the last value of an operand, for a test by `===`: only an identity-safe one (`identityOperand`, `Tree.identitySafe`), a text, a number, a boolean; a class or style list's written `Set`, which the runtime makes | nothing: an identity-safe value holds no cell that can be written in place |
    | `dom` | a skipped helper's or component's block, restated: the values a call made, of arguments that are all identity-safe, so the call is the same and its block holds what it held | rule 12: the markup held them while it was made |
    | `dom` | a `Show`'s key, or a `For`'s items and keys, kept by the runtime to match rows | not known: a breach of `boundary.md` §9.4.8 (#2504), out of this rule |
    | `inline` (`browser-inline`) | a **memo node** (since 2026-11-23): a `let` of the program's own `view` root that several binding functions read, directly or through another `let`, or that an event's handler, a helper's argument the event is in, or a branch region reads, computed into a slot of the mount in a pass that writes what it reads and read from the slot in every pass, later ones included (`memos`) | each `let` of a root that may be a program's `view` whose readers are not all values of one plain write: a dynamic attribute, a text hole, an `html` hole whose value holds no branch and no lambda, or a hole's call of another module's function with its callee and arguments, of an element the root's markup reaches through elements and fragments alone (`plainSite`, `Tree.valueShape`) (`keepsSharedLet`, over `Tree.letReaders` and `Tree.mayBeProgramView`; a value with no instruction of its own, such as a row's capture, reads every `let`), escapes where it is bound; a safe build checks every memo node against it |
    | `inline` | every other `let` of a root: a `const` of each binding function that reads it, made each time the function runs, before anything reads it; one that two binding functions of a helper's or an arm's root read is refused (`letsOnce`) | nothing to know: not kept |
    | `inline`, through the compiler (since 2026-12-11) | a `let` of a `view` whose body is a branch that binds a value and may have an effect, `Debug`'s alone: computed once per pass into a slot of the mount by its own entry, and read from the slot by every other entry of the pass (the region's, the statements'), each of which evaluates the `view`'s other `let`s again (`programViewLetSlots`) | escapes where it is bound (`MarkupTree.viewLetSlots`, above); a safe build checks every slot against it |
    | `inline` | the model, which the entry holds (rule 13); a `Show`'s kept value only when it holds no record and no list (`boundary.md` §9.4.8, amended 2026-11-27) | rule 13; nothing: an identity-safe value |
    | `ssr` (`node`), `toy`, `shared-toy`, `reference` (the corpus's oracle) | nothing: they do not `groups`, and render as the markup is made | nothing to know |

    A `let` the lowering keeps that the program then writes is a refusal, not a copy the compiler adds:
    the program writes a copy (`List.copy`), or makes the `let` from a list of the model.

    *Amended 2026-12-12 (#2975, code reader CR39).* The row for `inline` said "nothing of a root" and
    `inline` answered `keepsNoLet` from 2026-11-23, when memo nodes landed, and a slot of a branch
    `view`'s `let` (2026-12-11) was in no root, so no lowering was asked of it. `ys = { n = 10 +
    model.b, tag = "t" }`, read by two binding functions, was a memo node, and `zs = { ys | n = ys.n +
    model.a + 1 }` updated it in place in each pass that wrote `a`, which did not compute `ys` again:
    the page showed 13, 16, … where the copying build showed 12, 13, …
    (`browser/inline/MemoNodeRecordLive`). A branch `view`'s `ys = Debug.log "ys" { … }` was one slot,
    and `zs = { ys | … }` was evaluated, and wrote the slot, in each entry of the pass
    (`browser/inline/ViewLetSlotRecordLive`). Each is now kept; their dead twins, which write no kept
    `let`, show the same page in every build. The review of the fix found a third way to a memo node:
    `browser-inline` counts a value with no instruction of its own — a `For`'s or a `Show`'s capture,
    a path, an entry list — as a reader of every `let` (`Lower.valueReadsLet`), so a row beside a
    single text hole made the hole's `let` a memo node; `Tree.letReaders` counts such a value so too
    (`browser/inline/MemoNodeForCaptureLive`, `MemoNodeShowCaptureLive`).

    *The argument.* A call of the program's code by code that the walk does not follow is a call like any
    other (rule 2) when the walk knows where the caller gets the arguments (markup, the entry), and
    otherwise the code is in the default location (rule 8): it is handed values with no claim, so it may
    write none, and what it keeps was given up where the caller got it. Each row of the table is one of
    the two. *Research report 170 §4.1: no walk read a schema declaration, so the function named in a
    `via` never went to the default location; report 129 found the same of a `--library` build's
    exports.*

    **What a schema puts in a program, instruction by instruction.** Each instruction that a schema
    declaration or a use of one lowers to has one rule. *Research report 131: the check of the next
    paragraph took a tagged schema's constructor for code, and no walk evaluates the constructor of a
    pattern, so 54 of the 2 731 ownership roots, each a program that names a schema, stopped the safe
    compiler.*

    | Instruction | What the backend emits | Rule |
    |---|---|---|
    | `schema_member_top`, `ext_schema_member` (`Box.print`, `Box.schema`) | a compiled worker, or `S.schema` | code with no contract (§3.1, §3.2): its value is `outside`, and a call of it lets each argument escape; the workers call the `via`s, the row above |
    | `schema_ctor_top`, `ext_schema_ctor` (`Event.Set`) | `{$: "Set", a: payload}`, or the bare tag (`js/SchemaCtor.zig`, `Lower.ctorValue`), as for a type's constructor | **no code**: no function of the program runs. In a pattern it is a tag test (rule 6): no row describes its parts, so the pattern binds `unknown` over the scrutinee. Called, no row describes its parts either, so it is read as code with no contract (§3.2): each argument escapes and its answer is `unknown` over them. As a value it is `outside` |
    | `schema_via` | the conversion, made once where the module loads | the default location, above (`walkSchema`) |
    | `schema_value_ref`, `schema_expr_ref` | a reference in a `via` or a body | names code; walked where it is evaluated |
    | the plan: `schema_ref`, `schema_app`, `schema_paren`, `schema_record`, `schema_field`, `schema_value`, `schema_tagged`, `schema_variant`, `schema_as`, `schema_optional`, `schema_nullable`, `schema_parameter`, `schema_primitive`, `schema_target_top`, `ext_schema_target`, `schema_type_top`, `ext_schema_type`, `schema_type_ref`, `schema_ctor_ref` | the workers, and types | no code of its own: the workers call only the `via`s and the workers of other schemas (the rows above) |

    **The mechanical check** (`Check.checkCovered`, safe builds). Every instruction that names or runs
    code (`namesCode`: a reference to a value, a lambda, a call of any kind, markup; a constructor of a
    type or of a tagged schema is not one), in every declaration
    whose code the backend emits, was evaluated by a walk or accounted for by a rule (`Frame.noteWalked`):
    otherwise the build panics, naming the instruction. The kinds of declaration are a `switch` with no
    `else` (`value`: its body; `schema`: its `via`s; `foreign_value` and `vocab_markup`: JavaScript of a
    sibling or a runtime, rules 10 and 12; the others: no code), and so are the kinds of instruction: a new
    kind of either compiles only once it is classified. It is what found research report 170's fault
    again in one run: with `walkSchema` turned off, the first program with a `via` fails the check. A
    declaration whose walk gave up or passed its steps is not checked; it publishes nothing and its module
    authorises no write. *What it cannot catch:* a call with no instruction behind it — a name that the
    compiler makes up (a derived row, a dispatch edge, the entry's protocol, the workers of one schema
    calling another's, the exports of a `--library` build, a codec found by the name `codec`); a contract
    of `core/`, a platform or a `foreign` that is wrong; and a lowering that changes which calls run or
    their order. Each of those is a row of the table above, and a new one must be added to it by hand.

## 7. The module

Declarations are walked in dependency order, callees first (`Check.checkModule`); a contract crosses a
module as label paths (`Contract.publish`, `Contract.Reader`), so it means the same in every module. A
worded declaration's body is walked for its own lines, after every contract is known; its contract is its
words, and where the body reaches no JavaScript that can see a cell its contract describes, a word that
claims less than the walk found refuses the declaration; an alias's words are compared with the contract
of the function it names (§6 rule 10, *A worded body is checked against its walk*). A module whose walk reached a limit, or that is not an application
module, authorises no in-place write (`Enforce.checkModule`, `Hoists.finish`).

*Amended 2026-12-23 (#2569; `backend.md` §4, the amendment of the same date to *Every platform edits in
place*; specified, not built):* **core and the platforms are judged like the program, in two steps.**
- *Their refusals stop the build* (that amendment's slice 1). A refused or limited line of a list
  demand in a module of `core/` or of a platform is an error in every build that loads the module, as a
  refusal of evidence or of a kept writer already is; the gates hold that `core/` and every shipped
  platform walk with none. Their writes are still not authorised, and still copy.
- *They authorise their accepted list writes* ("or that is not an application module" above is
  withdrawn for them): a module's accepted `Dict` and `Set` writes from slice 2, and its accepted list
  writes from slice 3, are in its channel and are written in place. The rule that made the exemption
  sound, that every public writer copies (§12 item 5), goes for each kind with its copies. Their record
  updates stay spreads, so they publish no read-first rows (§11 item 10) and no `record_calls`.
- *A worded body is not trusted for a write.* A worded declaration's contract is its words, and where
  its body reaches JavaScript its walk is not compared with them whole (§6 rule 10; since 2026-12-24
  the part that is its own is, *What a worded body that reaches JavaScript does itself*). A write in such a body
  that the walk accepts on its callers' ground (a parameter's) would be judged at no call, because its
  callers read the words. Such a line is refused, in every package. A module whose walk reached a limit
  still authorises no write, and the limit is the error.

  *Amended 2026-12-24, the owner's decision that the words are trusted (§6 rule 10, *The words are
  trusted*):* this refusal and the comparison below are aids that catch false words. They are not
  the guarantee: the words of a worded body that reaches JavaScript are trusted, and its author
  makes them true of the whole body, JavaScript included. The paths listed below as not compared
  are limits of the aid, not soundness holes.

  *Amended 2026-12-25 (§6 rule 10, *The words are trusted, whatever the body reaches*):* a platform's
  words over a body that reaches no JavaScript are trusted too, and the comparison of that body is
  an aid. Core's words are not trusted on that ground: core's bodies that reach no JavaScript stay
  checked. The refusals that protect true words stay as §6 rule 10 scopes them, in core and in the
  platforms.

  *Amended 2026-12-25 (§6 rule 10, *A worded body of a platform does not reach JavaScript*, the
  owner's reserve rule, #3184):* outside core, a worded body that reaches JavaScript is refused
  (`worded_body_calls_javascript`), so this refusal and the comparison of the part of a walk that is
  its own (below) are reached only by core's 40 mixed rows. Their fixtures on test platforms
  (`run/WordedBodyJs*`, `run/WordedRowJs*`, `build/bad/WordedBodyJs*`, `build/bad/WordedRowJs*`)
  are refused with the new code, and a platform's row of that shape is a `foreign`.

  *Built 2026-12-24 (#3134; `Check.untrustedWrites`).* After `reachesJs`, each line of a worded
  declaration whose body reaches JavaScript that the walk accepted on ground `param` is refused, cause
  `words`, whatever the words say, except a send, which is no write and asks nothing of the sender (§6
  rule 13): a `written` word describes the write to the callers, but the walk is
  not compared with it, so no check says that it names the location written. A line of a lambda or a
  local function of the body on ground `callback-param` is refused too where it rests on what the lambda
  captured or on a function's answer (`Frame.restsOnCapture`: `f i = List.push (g ⊤) i`, with `g` the
  declaration's function parameter; the fourth reviewer of #3142; it is read only in a worded
  declaration, and it refuses a safe write of what a function the body made answers too, #3146). A
  lambda's own parameters are not
  the callers' ground: the walk judges each call of the lambda, and each callee
  it is handed to, by what that callee hands it (`call go xs`, `call List.map xss[*]`, which are refused
  where they rest on a parameter), and a lambda that writes its parameter and goes where no walk follows
  it is refused there already (its `value` line). Measured over the 3 515 roots of
  `bench/ownership-dumps.mjs` (core, every platform, the examples, the corpus): no dump changed, so no
  worded body of `core/` or of a shipped platform had such a line. `run/WordedBodyJsWrite` (code reader
  cr63's pair: `bump xs [ 5, 6 ]` printed `1,2,3,2` for the caller's `xs`) and
  `build/bad/WordedBodyJsWrite` are refused; `run/WordedBodyJsFresh` writes in place what its rows made.
  *Not covered until 2026-12-24:* every other fact of such a body's contract. Examples are a body that answers a parameter
  that its words call new (`fresh`), a body that keeps one that its words call `borrowed` (`Ref.set r xs`),
  and a body that hands a function parameter a value, or runs it, against its words (`cellupdate`,
  `once taken`). In each, a caller writes in place because of the words (the answer, its own argument,
  or in its lambda), and no line of the body is wrong. The walk cannot be compared with the words
  declaration by declaration: a worded callee (`Js.from`, `Js.to`) brings its words into the walk, and
  compared that way twenty rows of `core/` are refused, `List.copy` among them. The comparison would
  have to be per fact, for each fact that no JavaScript call can make. This was #3135.

  *Covered 2026-12-24 (#3135; `Frame.ownContract`, `Check.ownWord`).* The comparison is per fact: such
  a body's words are checked against the part of its walk that is its own (§6 rule 10, *What a worded
  body that reaches JavaScript does itself*), which is the walk's facts that came through no call of a
  callee that JavaScript can run past its words. `run/WordedBodyJsAnswer` (the answer, through a
  helper, and a keep), `run/WordedBodyJsHands` (what a function parameter is handed and is run) and
  `build/bad/WordedBodyJsAnswer` are refused, and `run/WordedBodyJsHonest`'s true words are
  accepted; `core/` and every shipped platform still check. `run/WordedBodyJsLaunder` (a function
  the body reads back from a cell, one a top-level value or a helper that reaches JavaScript
  computes, and a top-level `Js.Value` that holds a shared list) is refused too, and so is
  `run/WordedBodyJsCaptures` (a lambda that a row of `Js` or `List.map` runs, a local function, a
  lambda handed to a helper, each keeping or answering what it captured). A position the words
  state is asserted there, not judged (#3147); what a call of `Js` does (#3149), a wordless body of
  another module that reaches JavaScript (#3150), a body with no parameter or whose walk gave up
  (#3152), and the answer of a worded row that hands a parameter to unseen code (#3153) are
  trusted; `once` is not compared (#3151); a renewal from a captured function's answer inside
  `Js.pure` (#3154), a held function's answer through a helper that reaches JavaScript (#3155)
  a renewal of a cell at a location of a parameter through such a helper (#3156), a keep of the
  body's own that a later renewal in such a call can leave in place (#3157), and a renewal through
  a join of cells or by a lambda that JavaScript runs later (#3158) are not compared.

**A contract crosses a module whole** (*added 2026-12-11, #2920*). A contract holds layout numbers at
every depth: its own, each function parameter's and each held function's (`Fn`), and those of each
contract it holds, the functions it answers (`answers`, `answers_at`) and the known functions a holder
hands on (`Fn.hands`, §6 rule 2, *A function the holder knows*), whose own contracts hold more. The
places where a contract holds another are one list (`Contract.nested`), and the export of layouts, their
import, the cache block's index checks and `Enforce.madeFits` each walk it (`Contract.eachLayout`): a
number that no walk converts keeps the exporter's value and indexes the importer's table at another
layout, which reads the facts of one location at another's. A safe build checks, at each import, that
each layout the imported contract names is one its reader made. *Before, the import kept its own list,
which had no `Fn.hands`: a holder of another module that hands its function a function it knows itself
panicked the compiler, on `browser-inline` with no flag, or, where the numbers fit, read that function's
facts at other layouts.*

**A constant read once** (*added 2026-11-27, #2657*; `Mod.soleReference`, the `.top` arm of
`Frame.evalInner`). A top-level value is `outside` every frame (§3.1) because every reader has it. A
constant that is not `pub`, is no function, and that exactly one instruction of the module names has one
reader; where that instruction is in the body of another constant, evaluated by that constant's own
frame and in no markup (`Frame.onceInBody`: no lambda's or local function's body, which another frame walks, and no hole, which a lowering can evaluate where the markup renders, as often as it renders it; the module loader runs the rest once), and where that constant runs once (`Mod.runsAtLoad`: the backend defines both as plain constants, not as a memo per evidence as it does a constant with a `where` clause; `Frame.loaderRunsOnce`: its value holds no function and no foreign value, and it has no markup, since a lowering inlines a constant of markup at each place that shows it, `browser-inline.md` §8.2, and runs it there as often as it renders, as the `dom` renderer does per instance, and a program value's parts run at each mount), the reference is the
constant's evaluation: it is applied as a call of the constant's contract (rule 2), so what the
constant made and let escape nowhere is the reader's own, and a write of it runs in place. No other code
can read the value: the module's other instructions do not name it, another module cannot (it is not
`pub`), and host JavaScript cannot (a `--library` build exports every constant it can call, so the rule
is off there, as in a module with a name that a `via` keeps unresolved, `schema_value_ref` or
`schema_expr_ref`). *Before, `extended = seed ++ [ 3 ]` with `seed = List.range 1 2` read nowhere
else was refused, `unknown` (`browser/inline/InitializationTransfer`).*

### 7.1 What a build keeps between runs

*Added 2026-11-27 (#2549). Before, a run of the checker read and wrote no cache, so each build
checked every module again.*

A run of the checker reads and writes the module cache (*since 2026-12-22, every run that the checker
walks, one that enforces or a dump; before, only a run under a hidden `--ownership=` flag*; `fast-compiler.md` §8, *The persistent
cache, and its key*). **A module that the cache gives is not walked: what its walk made is read back, and
it is the same as a new walk makes.** Four rules keep that true.

1. **The key is the cutoff key, with the walk digest of each edge** (*amended 2026-12-23, #2718*;
   `Key.finishWalked`, `Incremental.claim`, `own/Surface.zig`). In a run that checks ownership the key
   of a module is the cutoff key of `fast-compiler.md` §8 (each edge gives its interface hash and its
   dependency digest, and `core_surface` covers the implicit core modules), followed by a **walk term**:
   for each edge, sorted by package and name, the edge's **walk digest**, and for a module outside core
   `walk_core`, one hash over the walk digest of each implicit core module (`Graph.implicit_core`: the
   prelude's modules and `Task`, which a build always holds and which a check or a walk reads with no
   edge). An edge is an import, a used prelude row, a minted type (`Schema` among them) or the markup
   vocabulary (`Graph.dropUnreached`). So an importer is walked again only when something that its walk
   reads of another module changed: a comment, a body that leaves each contract and each
   declaration's facts below as they were, a private type that nothing another module can read names,
   a schema's private conversion or a schema parameter renamed checks no importer again. A value
   added or removed, private or not, moves the module's contracts (there is one for each value) and
   checks each importer again.

   **What a walk reads of another module, the closed list.** Of a module `X` that is not the module
   walked (`own/Surface.zig` holds the list and each reader's name):
   - *(a) its contracts*, `Shared.published[X]` (`Mod.publishedOf`), as its block writes them, of the
     declarations of (b) (`Block.reachedHash`): each layout, and per declaration of (b) its index, its
     contract with the functions that it answers, whether its body reaches JavaScript and whether it
     is a view (rule 3); the derived facts, but those of a type of `X` outside (b); and whether a
     function can keep a message; *amended 2026-12-28 (#3284):* and the message facts of its
     types (`Published.msg_ctors`, `msg_kept`, `msg_made`, `msg_decodes`; §6 rule 13, fact 2, *a
     wrapper*), each named by its type, as an importer reads them.
   - *(b) the declarations that another module can read, with no position* (`Surface.View`,
     `Surface.Reach`): each that declares a value, a schema or a vocabulary row, and each type that
     one of these, a row of `X`'s interface (a type, a constructor, a type its terms name) or such a
     type names in a type, at any depth. A type that none names is `X`'s alone: no other module can
     name it or hold a value of it. Per declaration its index, its kind, its name, `pub`, `opaque` and
     `equatable`, its rung, its parameter count, its number of type parameters, its own kind, its
     summary size, the words of its three columns, its `where` clause, the type of its annotation, the
     root of its body (its tag, and for a name the name), and whether it has a schema body or a text
     import; per constructor its index, its name, its `failure` bit and the type of each argument. A
     type is a tree: per node its tag and its data, a name as its text, a module as its package and
     its name, and a variable that is a parameter of its declaration by its place, so that a parameter
     renamed is the same type. Each reader of a declaration of another module reads these: the constructor and
     alias readers of `Check.Mod` (`ctorArgType`, `termVar`, `aliasIsSender`, `entryShape`, `ctorInfo`,
     `recordAliasStep`, `keyedType`), its callee readers (`isWorded`, `isFunction`, `calleeKind`,
     `Frame.beniBody`, `Frame.jsCode`), `Family`, `Source.Adapter` and `Applied`, and the alias chains of
     `Prepass.aliasStep` and `Enforce.coreValueOf`.
   - *(c) its provenance* (`Mod.provenanceOf`): which declaration each value, constructor, type,
     schema and vocabulary row of its interface is.
   - *(d) its schema plan, as a walk reads it* (`Surface.planDigest`), where it has a definition or
     a codec: per definition and derived codec its declaration, its parameter count and its two
     endpoint terms through alias bodies (`Applied.schemaRoot`, `ofSchema`), and the tags of the nodes
     below its root, with a reference's argument count and the declaration that it names
     (`SchemaGraph.buildsFresh`, through `Mod.decodingRun` and `schemaCallFresh`). A conversion's
     expression, a parameter's name and a token are not on it: no walk reads them.
   - *the names of its declarations* (`Message.Names.declName`, which a walk reads to know what it
     calls, `Task.scope` or `Schema.list`): (b) holds those of its declarations.
   - *(e) the same of each module that `X` has an edge to, at any depth.* A walk follows an alias chain
     through a module that it does not import, reads the constructors of a type that an import's
     interface names, and reads the contract of a function that an import's contract answers. The
     walk digest of `X` is a hash of (a) to (d) of `X` and of the walk digest of each edge of `X`, so it
     holds them.
   - *(f) the implicit core modules*, which a walk reads with no edge (`walk_core`).

   A module that was not walked has no contracts, and its term (a) says so. A module whose
   contracts cannot be written (`Block.max_bytes`, a name that the session cannot write) gives its key
   in use as its term (a): that key holds every input of its walk. Two reads are not on the list,
   because neither can make a stored verdict wrong: what restoring a block checks of another module
   (`Enforce.fitsBir`, `madeFits`: counts, which can only turn a hit into a miss); and the text and
   the position of a line (`Message`, `Enforce.NameCtx`: a module with a line is never stored,
   rule 4). The count of `X`'s declarations is read as a bound alone, of an index that a term of the
   list gives.

   **Why an equal key is an equal walk.** A walk of `m` is a function of its own terms (its sources,
   the run's options and the ownership term, rule 2), of its type check, which its cutoff key fixes
   (`fast-compiler.md` §8, held by `check/reads.zig`), and of (a) to (d) of each module that it reads.
   Each module that it reads is `m`, an edge of `m` at some depth, or an implicit core module or an edge
   of one, at some depth: (e) and (f), and the guard holds a walk to that. The key of `m` holds the walk
   digest of each of these through its edges and `walk_core`. So two runs with one key give the walk
   the same inputs, and the walk is the same. A digest is made from what is in memory after a walk or
   after a restore, which are the same (the rule above), so a hit and a miss give an importer one key.

   **The guard** (safe builds; `Surface.Birs`, `Mod.publishedOf`). A walk reads the BIR of another
   module only through a `Surface.View`, and its contracts, its provenance, its plan and the names of
   its declarations only through `publishedOf`, `provenanceOf`, `Birs.note` and a guarded
   `declName`. In a safe build
   a view of another module panics on an instruction that the module's digest did not hash, and on a
   declaration or a constructor outside (b) (so does `declName`); the
   fields of a declaration that the digest does not hold (its tokens and comments, and its ranges of
   instructions, locals, references, spreads and parameter patterns, and a constructor's token) read
   as poison; and each reader panics on a module that is not the module walked, an edge of it at some
   depth, or an implicit core module or an edge of one, and on a module whose digest is not yet made.
   `js/SchemaGraph.zig` reads plans with no guard: what it reads is the second half of (d), and
   `planDigest` reads it through `SchemaGraph`'s own functions (`subtree`, `target`,
   `codecTarget`). A new read of another module is then a change of `Surface.zig` and of this
   list, or a panic in each test that reaches it.

   *Before (2026-11-27 to 2026-12-23, #2549): the key was the transitive one: an import gave its
   **key** to the key of its importer (`Key.finishTransitive`), so an edit of a module checked and
   walked each module that imports it, directly or not, again (`examples/conduit`: 57 ms warm, 167 ms
   after a comment in `Api`). Its core term, `core_epoch`, was over the key of each implicit core
   module (amended 2026-12-23, #2719; before that, over each module of core in the build, so the first
   import of a module of core that no module of the build imported before moved the key of each
   module outside core).*
2. **The key names the run.** The option string of each module has an ownership term, only in a run that checks ownership:
   whether the run enforces, `--library` for a module of the root package, whether another module of the
   build imports a module of the root package (a fact of the module graph that §6 rule 13, *A message a
   command builds*, fact 1, reads; `Graph.readsAsImported`: a module of core or of a platform reads as
   imported in every build, *amended 2026-12-23*, #2719), and the chain's markup
   settings (its vocabulary module, its markup type and its lowering; `Key.Options.ownership_context`). These
   are what a walk reads of the run and of no source (`Enforce.checkModule`, `Enforce.keptLets`). So no
   entry of a run that the checker does not walk is read by a run that it walks, and the reverse (*until
   2026-12-22: no entry of a run under v1 was read by this checker*); and a run that enforces reads no entry of
   a run that does not.

   *Amended 2026-12-23 (#3122, the manager's decision by #2718's principle: a module's term names only what
   its walk reads):* the chain's markup settings are in the term of a module whose walk can read them, and
   only there: a module of a platform, one that imports a module of a platform at some depth, the
   vocabulary module, one that writes markup, and one that builds a record with a `view` field, which a
   lowering finds a program's `view` slots by, in a module that need reach no platform (`Key.ownTermsOf`,
   `reads_markup`, `hasViewField`). A walk reads them
   only of a value of a platform's type (`Check.Mod.isMarkup`), of a program's `view` slots or of a
   module's markup roots (`Enforce.keptByLowering`), and a type is declared in a module of the import
   closure, so the walk of any other module is the same under every chain: `check` with no platform and
   `build --platform=node` read each other's entries of core and of a program that imports no platform.
   Whether the run enforces record demands (`Session.enforce_records`) is no term of the key: no walk
   reads it (`Check` has no field of it), and of the verdict only a refused record line (which stops a
   run that enforces them and stays out of the channel of one that does not) and a limit that is an
   error only where they are enforced read it (`Enforce.walkModule`). The block says whether its
   verdict read it and the value it read (`Block.Module.records_read`, `records`, block version 14),
   and a run of the other value reads such a block as a miss (`Enforce.restore`) and walks the
   module again. `--library` is the same (`Check.Result.library_read`, `library`): a walk reads it at an
   export that host JavaScript calls (`walkExports`), a view root (`viewRoots`), a constant read once
   (`soleReference`) and a message that no other module can build (§6 rule 13, fact 1), and where it
   reads none of them the walk is the same with either value, so `check` and `build --library` read
   each other's entries of such a module. Before, the term named `records=`, `library=` and the markup
   settings in every key, so every key of core and of the program moved between two runs that both walk.
   *The same day:* a module that the Driver does not walk because an import of it, at some depth,
   reported an error, and whose own check reported none, is stored with a block that says so
   (`Block.Module.unwalked`, `Enforce.keepUnwalked`): it publishes nothing and authorises no write, as
   the module is in a cold run. A run reads such a block only where an import of the module still
   reports an error (`Enforce.restore`, `Driver.dependencyErrors`), which is the run where the walk
   is skipped too; in any other the block is a miss and the module is walked. So the block stands
   for no verdict that a walk would make.
   *The same day:* a layout whose last entries are another layout's, each under one label (a record type
   whose field holds the next record type), is written as its own entries, that layout's number and
   the label (`Block.Writer.tailOf`), and a reader appends them back (`Reader.resolveTails`; a tail that
   comes back to its layout is a bad block). Written whole, a chain of nested record types gave a
   block that grew with the square of its depth.
3. **The entry holds the checker's block** (`own/Block.zig`), in the `ownership` section of the cache entry:
   - the module's contracts as its importers read them (`Contract.Published`): each layout, each
     contract with the functions that it answers and their contracts (`Contract.Made`), each fact of
     a derived method, which bodies reach JavaScript, whether the module can keep a message, and
     which declarations an importer may name only as a piece of a view (`Published.views`);
   - the lowering channel (`own/Hoists.Table`), the reads that the lowering reads first
     (`Reads.Read`, §11 item 10), and the calls that write a record argument in place
     (`Driver.record_calls`). Whether each record update of the module is accepted
     (`Driver.records_in_place`) is read off the channel again, as the walk reads it.

   Each thing that a walk leaves for a later phase is in the block or is made again from it. A walk
   that leaves a new one without that gives a build with the cache another output than a build with
   none; the build sweeps of `bench/ownership-cache.mjs` compare the two, with and with no
   ownership flag.

   A block holds no id of a session. A field is written as its name, not its text rank, a type as
   its package, its module and its name, not its `TypeId`, and the module of a declaration that a
   contract answers as its package and its name, not its index. A label's `head` is a `TypeId` where the label
   is a constructor's argument, an opaque type's slot, or a member that is a list, an opaque value or a
   cell; it is 0 for each other label. The reader gives each name the id of its own session. A name that
   the reader's session does not have, or a block that does not decode, is a miss: the module is checked
   and walked. The facts of the derived methods are kept in the order of their types' ids, because an
   importer finds one by a binary search (`Contract.derivedFact`): the reader puts them in the order
   of its own ids again (`Block.read`, #2743). Before, it kept the writer's order, and a block
   whose facts were then out of order was a miss (`Block.valid`), never a wrong search. A module has
   such facts for its own types only, and the ids of one module's types rise in the order of its
   declarations in each session, so no program has shown the other order: the sort is a guard.

   **A block has a digest of its bytes, and the reader checks it first.** A flag of a contract is one
   bit: a block with one changed bit can decode as another contract, and the structure checks cannot see
   that. *The review of #2549: one bit of a file turned a refusal into an accepted write, and the
   importer was then stored with that verdict under its own key, so the wrong verdict stayed after the
   file was repaired.* With the digest a changed, a missing or an added byte is a miss.

   **A block is at most 32 MiB** (`Block.max_bytes`), and a module with a larger one has none: it is
   walked in each build. The cache reads no entry above 64 MiB (`cache/Dir.max_entry_bytes`) and now
   writes none. The entries of a layout share their first labels, and each is written as the count it
   shares with the entry before and the labels after it. *Before, a chain of types nested 240 deep, with
   a function for each level, had a block of 83 MB for 38 kB of source, which each build wrote and none
   read.*

   **A new field of `Contract`, `Fn`, `Path`, `Src`, `Effect`, `Made`, `DerivedFact` or `Published` that
   can hold an id of a session is a compile error in `Block.zig`** until the block writes it by name (a
   field of at most 16 bits, or of a type that is written field by field, needs no change): a field that a block drops reads as its default at
   the importer, and the default of a fact such as `switches`, `hosts` or `casts` is the optimistic side.
   A safe build decodes each block that it writes and compares the result with what the walk made
   (`Block.same`). *Amended 2026-12-13 (#2977):* a contract's flags are 16 bits (`Contract.Flags`), each
   written as two bytes, and a block is version 7: a block of version 6 wrote them as one byte each. *Amended 2026-12-14 (#2992):* a source has one more field, `parked` (§13 item 12, *What the body stored*), and a block is version 8. *Amended 2026-12-16 (#3005):* a source has no `parked`, the bits of `flag_p` and `flag_q` are no flags, a contract has `moments` (§13 item 11, (E)), and a block is version 9: the reader of a block of version 8 misses, so the module is walked again and its entry written anew; the key needs no new term: it holds the compiler build id (`Key`, `build_id`), which every change of the checker moves, and the block version is the reader's first check, so an entry of an older checker is a miss either way. *Amended 2026-12-22 (#3084):* a contract's arms may match no parameter (`arm_param` is `arm_any`: the arms of a callee's answers, §6 rule 7), which a block of version 10 never held and its reader refused, and a block is version 11 (version 10 was `whole`, §6 rule 2). *Amended 2026-12-23 (#3108):* a function parameter's `Fn` has `within` (§13 item 12, *A defect*, (d), *In the frame*), and a block is version 12.
4. **A module with a line that stops a build is never stored.** That is each module for which
   `Enforce.checkModule` made a diagnostic (a refused write, a false word, a limit), also when the
   check drops the diagnostic later because another module has a type error (`Check.run`). A module
   that was not walked at all (an error reached it or one of its imports) is not stored either. A
   module with no kept types has a block that says "not walked": the reader publishes no contract of
   it, as the walk does.

**The checked core** (*amended 2026-12-23, #2719*; `fast-compiler.md` §8, *The checked core, embedded*).
The checked core in the binary holds the entry of each module of core and of each platform that the
binary carries as a run that checks ownership makes it: the checker's block in the `ownership` section, under the key that
such a run computes. A run that checks ownership looks up each such module in it before the cache directory, with
or without a cache directory and with `--no-cache`, as every run does, and a row that is there is read by
`Enforce.restore` as a hit of the directory is. *Before, a run that checked ownership did not read the checked core
(`Session.Options.no_pack`): each first build of a cache directory, and each build with `--no-cache`,
checked and walked each module of core and of the platform. On the branch's CI, the pages of
`browser-inline` paid for it: about 10 s for one page of `Gpu`.*

- **What a row holds.** The cache entry as `Session.entryBytes` writes it: the interface, the
  dispatch sidecar, the schema plan, the type keys, the module's diagnostics and the checker's block (item 3).
  The block holds each thing that a walk leaves for a later phase: the contracts with their words and
  the facts of the derived methods (`Contract.Published`), the lowering channel (`Hoists.Table`), the
  reads that the lowering reads first (`Reads.Read`) and the calls that write a record argument
  (`record_calls`); `records_in_place` is read off the channel again (`Enforce.restore`). So it holds
  what `Enforce.keepBlock` writes and `Enforce.restore` reads, and no other thing: a field that a walk
  leaves and the block does not hold is a defect of item 3 for the directory too. The pack also holds
  the module's reachability edge lists under the ownership key (`EdgePack`): they are a function of the
  module's check and not of its walk, and the same bytes as those of the run that checks no ownership. It holds no printed text
  under an ownership key: the text that a build that checks ownership lowers reads the checker's channel and reads, which the rows of
  `EmitPack` were not made with. Such a build lowers and prints each module.
- **The key.** The row's key is the module's key as a run that checks ownership computes it (items 1 and 2): the
  build id of the compiler, which each change of `src/`, `core/` or `platforms/` moves; the module's
  package, name, source and sibling; its option string with the ownership term (whether the run enforces,
  the chain's markup settings, `--library` for the root package, fact 1); the core term over the
  implicit core modules; and the interface hash, the dependency digest and the walk digest of each
  edge, and `walk_core` (*amended 2026-12-23, #2718*; before, the key of each import). A changed core
  source or platform source is a new build id and a new source hash. Another chain is another markup
  term, another option string or another term of an edge. `--library` reaches no module of core or of a platform, and fact 1 reads
  as imported for each of them (item 2), so neither is a term that two builds give differently for a
  row. `--core-root` and a platform read from a directory read no row (`Session.packCovers`), as for
  every other run. `--cache-build-id` changes every key. So a row is read only under the key of a walk
  of the same inputs, and the kernel's rule holds: a module that the pack gives is the same as a new
  walk makes.
- **Which rows the maker makes.** `core_pack_main.zig` runs the checker over core alone and over each chain,
  after the runs that check no ownership, as `check` and `build` run it: it enforces on a chain that edits lists in place
  and on no other. Whether a run enforces is the one term of the ownership key that the commands give
  differently: a `dump` never enforces, and `--ownership-everywhere` (test-only) enforces on each
  chain. Such a run finds no row where its term is the other value, and checks and walks core and the
  platform from source, as before: a row for each value would double the ownership rows for test-only
  runs (measured on 2026-12-23: the pack was 18.1 MB, 57.5 MB with both values and 37.8 MB with
  one). Each run is the run of `beni check --platform=<name>` with each module of core and of the
  chain a root (`Session.isLazy`). A module of core or of a platform is never stored without a block,
  and the maker refuses a pack that does not hold an entry and the edge lists for each module of each
  run: a module whose walk makes a diagnostic (a false word on a platform's row, §6 rule 11, a refused
  write, a limit) has none, and stops the build of beni with the diagnostic. So a platform's worded rows
  are checked where they were (`Enforce.checkModule`), when beni is built, and a build that reads the
  row reads a module whose rows held.
- **Ordering.** Each key is a function of the sources, the build id and the run's options, and not of
  the order in which the workers finish (`fast-compiler.md` §10): the maker's runs are in a fixed
  order, a row that two runs make is one row, and the pack's rows are sorted by kind and key
  (`Pack.Writer`). A block names no id of a session (item 3).
- **A dump.** `dump --stage=ownership` reads and writes no cache. It walks each module that it reports
  on (`Session.walksForDump`): its report is of the walk. It never enforces, so it reads the checked
  core for each other module on a chain that is not in place, and on an in-place chain it finds no row
  and walks each module.

## 8. Resource limits

**Every walk ends, and its work is bounded by design.** Research report 168 found a walk that did not: a
function whose local closures form a DAG, each capturing the three of the level below, made `flow` follow
each of the 3ᴺ paths through the captures. Four rules bound each walk that can reach one thing by many
paths:

- **`flow` judges each function once for each use** (`FlowKey`). A judgment reads the function, the
  holder's contract, the capture, the captured values, and two facts of the use above, set where the use
  is made: whether it is the default, and whether a holder above writes what it handed on
  (`Use.up_rewrites`). The key holds every fact of the use a judgment reads, those no use that reaches
  `flow` sets today among them (a use of held functions, `Use.held`; the frame's own held draft,
  `Use.di`; an entry's default, `Use.entry`; *amended 2026-11-27*, #2712): a key that left one out would
  hand one use another's judgment the day a use with it reached `flow`, and that must not rest on
  where `flow` is called from. So are the call's site (`Use.site`: its instruction, callee, arguments'
  instructions and other operands, by value), which `captureCells` reads, and whether each holder on
  the way runs the function once (`runsOnce`, reading `Fn.once` above the use): every use made in one
  memo's lifetime copies its parent's site, and only core's cell rows set `Fn.once`, but the key does
  not rest on either (*amended 2026-12-07*, #2749). A judgment that read nothing else above its own use is kept for the rest of the
  walk, and an equal use reaches it again for free. A judgment that read more is judged again on each
  path: one that read the use above it (`upOf`; also where it reads the other captures of each
  closure on the way, `captureCells`, *#2772*), a key (`freshAtom`: a key names the whole path of
  holders), a draft of the frame's own function, or what an answer was handed (both grow while the walk
  runs). A judgment that meets itself in work gives up (§3.3): its function reaches itself through what
  it captured.
- **A walk of values** (`leaves`, `leavesOwn`, `reach`) walks each value once for each set of entries
  in one walk, and copies what it found, without repeats, where it reaches the value again. The atoms of
  a value are a set and its `dup` is its own, so the copy is what a second walk would find.
- **A join is walked once** (*added 2026-12-12*, #2965; `join_memo`, `joinKeeps`). A join below the
  value a walk of values started at is walked once in the frame for each set of entries and each
  context of the write in judgement, and copied where a later walk reaches it: it never changes once
  it is made (the runs of the roots it holds are made with them), and the one fact
  of the walk it is read in that its atoms depend on is the context of the write in judgement, which
  selects the arms walked (`armLive`), and which is in the key. *Amended 2026-12-19 (#3036): the key holds
  that context as the join reads it (`joinJudge`).* Each arm of each join that the walk of the join can
  meet is at or below one arm of the tree (`joinScope`, kept for each value in the frame, `scope_memo`).
  Where the write is not below that arm, each of those arms is on a run with the write exactly where
  that arm is (below the lowest arm around both, each of them takes the way that arm takes), so the
  walk is the walk with no write in judgement where that arm is on a run with the write, and the key
  holds no context: the join is walked once for every write before it, not once for each. A value of
  no claim or a closure meets no join that is kept (`leaf_wide`), and is read as meeting none. It is not kept where the write has a
  set of paths (`judge_set`), inside a check (`quiet_n`, whose walk tags no atom with an arm, §9),
  past the budget, or where the walk met a function value or a value of no claim (`leaf_wide`: what
  such a value holds can grow while the walk runs). What it keeps is the copy that the walk kept and
  counted (`leafKeep`), and each later copy of it is counted.
  *A chain of value-giving `if`s (`e₂ = if c then List.push e₁ 1 else e₁`) walked, at each line,
  each join before it again: each value is a join of the line before.*
- **A join keeps the run of an arm that is a join of arms inside it** (*added 2026-12-19*, #3036;
  `Seg`, `armSettles`, `uniqueJoin`). The run of a join is its live arms' runs, each atom met with
  the arm it was found through (`meet`), and then made unique and thinned (`uniqueThin`). Where an
  arm's value is itself a join whose arms are all arms of a `case` at or below that arm, and its run is
  one that `uniqueThin` kept, of 32 atoms or more and with no atom of root 0 (*settled*), the meeting
  leaves each of its atoms as it is: the inner walk met each atom with an inner arm, and `meet` keeps a
  context that has a part at or below the arm it meets (`meetArms` answers `had` where the arm is
  around it or around a part of a meeting; `chainInside` where a call's path in it is). So no meeting is
  made for it. And where every other arm's run is in arms of the tree below its own arm (`segUnder`), no
  atom of one arm's run is one name with an atom of another's (a name holds its context, two arms of
  one `case` have no arm of the tree below both, and a meeting is no arm of the tree), so `uniqueTail`
  and `fewReadings` of the whole run are the same of each arm's run alone, read by the table as the
  whole run is; and of a settled run they keep at most that run, which they kept: a second pass can
  only leave out a name that another atom of it covers (`uniqueTail` puts a name that covers an earlier
  one in its place and compares it with no other) or a reading of a name it keeps, and each test of a run
  answers for those as for the atom they are a name or a reading of (*A run keeps each name of a cell
  once*, *A run keeps few readings of a name*), so the run is kept as it is. The settled run is not
  compared or counted again (a unit), and each other run counts what the whole run counts for its atoms.
  A join walked through one arm whose run is settled keeps no copy of it (`JoinKept.alias`): its run
  is that arm's. And a join whose run begins with its first arm's settled run, which the memo of the
  walk (`leaf_buf`) or of the frame (`join_buf`) kept last, keeps only the rest after it (`seg_leaf`,
  `seg_join`): the run of `n` nested joins is kept in about n²/2 atoms, not n³/3. Each copy counts what it
  copies, and a safe build compares a run kept so with the run the walk found. Past the budget a walk keeps nothing (`leafKeep`). A safe build makes the run again
  from the whole (§9).
  *Amended 2026-12-20 (#3039): a join may have several settled runs*, one for each arm that is a join
  of arms inside it, beside runs in the tree. The argument above holds for each pair of arms: a context
  of a settled run has a part at or below its own arm, and no context of the walk has parts below two
  arms of one `case` (an atom found through an arm of one is never in a value the other arm's walk
  reads). So the whole run is made unique and thinned as each of its runs alone is. Where more than one
  run holds atoms of root 0, the first is settled and holds `outside_atom` alone, and no other settled
  run holds one.
  *A write that takes a function and then an `if` whose `then` arm holds the next level, nested `n`
  deep (`Ref.update r λl → List.push l i`; also with a `case`): the cell's version after each level
  is a join of the version below it and the one before it, so the later read at the end held about
  n²/2 atoms, and each of the `n` writes walked it again, each join meeting, making unique and
  thinning every atom of the joins below it: n⁴ steps, at the cost of a hash table of the run for each.
  At depth 100 the walk passed its budget in 1.3 s, at 400 in 10.9 s, at 600 in 17.9 s, at 2.6 to
  4 GB (ReleaseFast; blind round JL). Now the `if` is judged up to about 100 deep (0.12 s), and from about 200 deep the walk passes its budget of steps, in 0.2 s at 400 deep and 0.44 s at 800 deep (460 MB); a `case` on a list 300 deep passes it in 0.17 s (before: 5.4 s). Across the writes that take a function or not, `if`, `case`, `?` and value-giving `if`, a write before the arm, in the other arm or both, in a closure, a fiber or a page's `update`, at 50 to 800 deep, each program is judged or a limit within 0.71 s. `test-perf`, *writes before arms nested deep*.*
- **The later reads of a write walk each value once** (*added 2026-12-12*, #2965; `reach_no`). While
  the later reads of one write are judged (`finishDemands`), a value that a walk of `reach` found to
  reach none of the write's atoms is passed over by the walks of the reads after it: the write, its
  time, its context and `reach_later` are the same for each, and `reach` reads nothing else, as a
  value met again within one walk is passed over already (`reach_seen`). A walk that found an atom
  keeps nothing, and a check keeps nothing (§9). *In the chain above, each later line's read walked
  every join of the chain again for each write before it: n³ steps.*
- **A later read leaves out the runs that are old for the write** (*added 2026-12-28*, #3277;
  `drop_old`, `dropRun`). A read of a part of a value (a masked read) is tested by the atoms that
  `leaves` finds for each entry read (`useReaches`). Where a run of a root the frame made has every atom
  an old name for the write in judgement (its earliest `dead` is at or after the write's time, the test
  of `runReaches`, `runOld`), that walk does not copy the run: it is a unit, not a copy. While a probe
  is judged (`judge_probe`) no run is dropped, since an old name then also counts a renaming (`ren`),
  which the run's earliest `dead` does not show. The test that
  reads the atoms passes over each old name (`atomsReach`), and no name the walk keeps is one that an
  old name covers, since a name that covers another is old for no write the other is not old for
  (`nameCovers`); so the run that `uniqueThin` keeps answers as before, and only the work changes. The
  walk keeps what it finds under keys of its own: a value it walks twice is walked once (`LeafKey.drop`),
  and a join below it once for each write and its time (`JoinKey.at`); what a walk without the rule kept
  holds every atom the walk would keep, and old names besides, so it is read where the walk has no copy
  of its own. A join that the later reads of every write walk alike (`joinJudge` reads no context) is
  walked without the rule, and kept as such, so that it is still walked once for every write (*A join is
  walked once*); and so is a value of no claim or a closure, whose atoms are kept for the frame
  (`whole_at`). *A chain of `case`s on the answers of calls that each write the record they are handed
  (`b₂ = case apply b₁ k of Ok nb → nb; Err p → { b₁ | log = List.push b₁.log p }`) gives each line's
  record a new name whose run holds every older name of its cells, about 12 for each line before it: a
  read of line j copied 12j atoms for each write before it, n³ units, and 34 lines were a limit. Each
  run of a later line is old for every earlier write, so each read is a few units. What is left is
  quadratic: each line copies the older names into its record's new name (`meetRun`, `uniqueThin`,
  `fewIn`), and each write tests each later read, a few hundred units a pair. A chain of about 60 lines
  is judged in about 0.1 s (ReleaseFast), and one of about 70 is still a limit (#3277).*
- **A later read that holds no name the write can have is no pair** (*added 2026-12-29*, #3298,
  #3277; `Floor`, `floorApart`). The test of a pair finds a cell of the write only where an atom that
  it reads of the later read (`reach`, `leaves`, and the base of each answer among them, which
  `atomsReach` reads too) overlaps an atom of the write and is no old name for it (`isOld`: its name
  became old at or after the write's time). Two atoms overlap only at one root and one entry
  (`overlap`); `rootDirect` reads, besides, the write's atoms of the read's own root at any entry. So
  where no atom of the read that is not old for the write is of a root and an entry of the write's
  atoms, and no root that the read reads directly is a root of the write, the test answers that the
  read reaches nothing, whatever it walks. Each value read has a **floor**, made once in the frame
  where the first pair asks (`valFloor`, `rootFloor`), over every atom that a test of any write can
  read of it, of every entry and every arm (more than any one test reads); of an answer root that is
  its base and the base of each answer in its base, the two levels that `rootReach` and `atomsReach`
  read (`g (g xs)` holds `xs` two levels down). Its atoms are kept in 16
  groups by a hash of root and entry (`floorGroup`), so two atoms that can overlap are in one group.
  Of each group it holds the lowest root of the atoms whose names never became old, and of the others
  the lowest root and the earliest time at which a name became old; and it holds the lowest root read
  directly (`any`). A pair is passed over where, in each group that the write has atoms of, those
  roots are above the highest root of the write's atoms of the group, or the earliest time is at or
  after the write's, and `any` is above every root of the write (`floorBelow`). Then each atom of the
  read is of no root and entry of the write, or is old for it; the pair was never a later read of the
  write, and the unit that the pair counts is all its work. *Amended 2026-12-31 (#3417):* the floor
  also keeps, over `any` and all its groups, the lowest root of names that never became old, the
  lowest root and the earliest time of the others (`FloorLow`), and where those pass the write's
  highest root and its time, every group passes and none is read: the same answer at a fraction of
  the work. A safe build reads the groups too and stops where they disagree. The bytes a floor
  counts do not count them, so that no walk reaches a limit sooner. Where the floor is not apart, the floor of
  each arm of a join that can be the value while the write runs (`armLive`, the arms that `reach` and
  `leaves` walk) and of each part of a construction is read in its place, to 8 deep (`valApart`), a
  unit for each. The floor of a closure and of a value of no claim is that of the atoms that `leaves`
  finds of it with no write in judgement, and of each capture or value it is made of. A value has no
  floor (`wide`), and its pairs are walked, where it is met inside its own floor (a closure that
  captures itself), where a closure in it captures a local that the frame has not bound yet (the walk
  of the capture, `capVal`, would walk a lambda or give the frame up), where it reads a part that its root's layout does not name (`entryReaches`
  reaches every write there), and where the walk that made its floor reached the budget. Neither a
  probe (`judge_probe`, whose old names read `ren`) nor a check that counts no work (§9) reads a
  floor. A safe build walks the first 1 024 pairs of a frame that a floor passed over again, and stops
  where one reaches (`checkFloor`). *The chains of #3277: 64 lines are judged about 20% faster, and
  the limit moves from about 70 lines to about 90. What is left is quadratic: the history in each
  line's run (#3298).*
- **A later read of a closure reads the closure's kept atoms** (*added 2026-12-29*, #3331, #2963;
  `laterKept`, `keptReaches`). A later read of a closure is tested by the atoms that `leaves` finds of
  it (§6 rule 3, `reach_later`), and that walk reads each capture through the joins it holds, each
  only in the arms that can be the value while the write runs (`armLive`): one walk of the captures
  for each write. The closure's floor walks it once with no write in judgement, every arm
  (`valFloor`). Those atoms are now kept for the frame, and each later read of the closure tests them
  first. **Where none of them reaches a cell of the write, the read reaches none**: the walk with the
  write's context reads some of the arms that the walk of every arm reads, and meets the atoms of each
  with the same arms (§6 rule 7). Where `uniqueTail` or `fewReadings` keeps another atom of a name
  than the walk with the write's context keeps, the atom it keeps covers the other in time, in the
  same contexts (`nameCovers`, `readKey`; §8.1 rule C), so it is not old where the other is not, and
  it is live where the other is. **Where one of them reaches a cell of the write, the walk with the
  write's context decides**, as before. The kept atoms are not the answer there: an atom of an arm
  that the write's context leaves is not always one that `atomLive` reads as of that arm, since a
  meeting keeps the innermost and the outermost arm only (§8.1, *Item 3, amended*). Of
  `x = if c then r₀ else s`, `r₁ = Maybe.withDefault (Maybe.map k (bump r₀ _)) x`, `z = if d then r₁
  else s`, an atom of `r₀` in `z` has the arm of `c` and the arm of `d`: the arm of `withDefault`'s
  `Nothing`, which the write of `r₀` in `map`'s `Just` leaves, is gone. The check of core failed
  where the kept atoms were the answer (#3331). The kept atoms are indexed once, where the second pair
  reads them (the first is walked, as before), and used while the index passes over more reads than
  it leaves to the walk, give or take 3 (`laterIndex`): by root and entry, each kept atom and each atom of the base of a kept
  atom of an answer root (which `atomsReach` reads beside it; *amended 2026-12-31, #3450: read apart, by their answers, `keptBases`*), in each key by the earliest write for
  which it is not old by its `dead` (`isOld`). A pair reads the keys of the side with fewer, a
  lookup each: the write's index (`w_ix`) or the kept keys that hold an atom not old for the write.
  The atoms of a key that both have, not old for the write, are tested as `atomsReach` tests them. A
  write of at most 32 atoms is read atom by atom, and where the lookups would count as many units as
  the kept atoms, they are scanned. So the pair counts its keys and its tests, and not a walk. The kept
  lists and their index are stores of the frame that the bound of what a walk holds counts
  (`later_kept`, `later_kepts`, `later_buf`, `later_ents`, `later_cands`, `later_runs`). Nothing is kept or read inside a check (§9),
  past the budget, or where the floor made no walk (a capture not bound, a value met inside its own
  floor): then the walk with the write's context is the test. A safe build tests the first 1 024
  reads of a frame that the kept atoms passed over again (`checkLaterKept`). *The arms form of #2963
  (`rᵢ = Maybe.withDefault (Maybe.map k (bump rᵢ₋₁ _)) …`), a profile build with no budget: the
  check's units at 32, 64, 128 and 200 lines fall from 2.00, 11.94, 77.68 and 271.92 M to 1.41, 6.35,
  34.30 and 109.98 M, and the closure path from 45% of them at 128 lines (34.84 M, a walk of 2.7
  million atoms) to 9.3% (3.18 M: 0.43 M for the first read's walks, 2.75 M for the lookups). The other four forms count the same units. What is
  left is the later reads that are not closures, 76% of the units at 128 lines, which grow 6× for each
  doubling (§8.1, *As built 2026-12-29, slice 3*).*
- **A later read of a local root reads the root's kept atoms** (*added 2026-12-30*, #3349, #3298;
  `rootKept`, `keptReaches`). After `rootDirect`, a later read of a root that the frame made
  (`rootReach`, `.local`) tests the runs of the root's entries (`rootRuns`: `runsReach`,
  `runReaches`): one walk of the root's runs for each write. From the third later read of the whole
  root in the frame (`root_walked`: the first two are walked and keep nothing), the atoms of every
  entry's run of the root (`readLen` of each) are kept for the frame, and each later read of the
  whole root tests them first, by the index and the test of the kept atoms of a closure
  (`laterIndex`, `keptReaches`, above). **Where none of them reaches a cell of the write, the read
  reaches none**, and this is exact: the walk reads the runs of the entries, less the runs that
  `runOld` finds all old for the write, which reach nothing, so a subset of the kept atoms; each kept
  atom is tested by `atomsReach`'s own test (`isOld` with `judge_probe`'s `ren`, `atomLive`,
  `pairLive`, the bases of answers, `skip_answer`), read when the pair is tested; and the runs of a
  root do not change while `finishDemands` judges the later reads (the only time that the kept atoms
  are made or read), since a root's entries do not change once `deriveLinear` ran over them, and only
  such a root keeps atoms. **Where one of them reaches a cell of the write, the walk decides**, as
  before. A read of a part of the root is walked, as before: it reads the runs of the part's entries
  only, so the kept atoms of every entry would say "yes" where its walk says "no", and the test of
  them would count more than the walk (§8.1 rule D; the safe check below found such pairs at up to 13
  times the walk's units). The read that makes the kept list counts a unit for each atom copied, and
  its index as a closure's. Two rules of `keptReaches`, for both kinds of kept list: where no key
  holds an entry that is not old for the write (`laterLive`), the test is a step, since each kept atom
  is old for it; and where the write is not indexed (`wIndexed`: at most 32 atoms) and fewer keys
  than `Loc.lookup_units` hold such an entry, the entries of each such key are tested first, as
  `atomsReach` tests them, and the write is scanned for the key's atoms, a unit for each of its
  atoms, only where one of them is live for it: no lookup of the write atom by atom, and an entry of
  another arm (`atomLive`) counts the step that the walk counts for it. The kept lists of roots (`later_root`) are stores of the frame
  that the bound of what a walk holds counts, as the kept lists of closures are. Nothing is kept or
  read inside a check (§9), past the budget, or for a root whose entries are not made. A safe build
  tests the first 1 024 reads of a frame that the kept atoms of a root passed over again
  (`checkRootKept`). *Measured in §8.1, *As built 2026-12-30, slice 6*.*
  *Amended 2026-12-31 (#3450): a write that is not indexed is read by keys, each once.* The second
  rule above held for fewer than `Loc.lookup_units` kept keys; with more, the test looked the write
  up atom by atom, and tested a key's entries once for each atom of the write of that key. A write
  of 14 atoms over 4 keys, against a kept list of 25 atoms whose 5 keys hold an entry not old for
  it, counted 126 units where the walk counted 40, and the safe check stopped there. Now a write that
  is not indexed is read by the kept keys that hold an entry not old for it, as the second rule
  says, whatever their number (`keptByKey`), unless the write's atoms sorted by key (a unit for each
  atom and each level of the sort) and a lookup for each of its atoms count fewer units than those
  keys are: then each key of the write is looked up once, and its entries are tested once against
  every atom of the write of that key (`keptByWrite`). The first counts at most twice the walk: each
  entry tested is an atom that the walk tests, a unit where it is old or of another arm, and the
  scan of the write for a key is counted where the walk counts the comparisons of a live atom of it
  with each atom of the write. The second counts fewer units than the keys are, and the test of
  each key's entries once. The bases of answers are no longer entries of the index: each kept atom
  of an answer root with a base is kept apart, by `from`, and after the keys, for every kind of write,
  the base of each such answer atom that is not old for the write, of a live arm and not the answer
  the write skips is read as `atomsReach` reads it: an atom of it that is old or of another arm
  compared with nothing and counted nothing, another compared with the write's atoms of its key (a
  lookup, for a write that is indexed) or with each atom of the write (`keptBases`). So the answer is
  tested once, as the walk tests it. An index of the bases by their keys tested the answer again for
  each atom of its base, and a base of seven atoms under an answer of another arm counted 56 units
  against the walk's 22 (the adversarial review). A write that is not indexed and holds more than 32 atoms (past the budget, or no
  memory for its index) is scanned. Fixtures `run/RootKeptBoundLive`, `ownership/RootKeptBases`.
- **A renewal that a holder the walk does not follow makes costs its width** (*added 2026-12-29*,
  #3293). `knob world turn = Cmd.perform λ_ → Ref.update world turn` over a `Ref` of a record of n
  fields: the closure renews every field of the cell with the answer of the captured `turn`, and
  `Cmd.perform` is a holder the walk does not follow. Its walk cost n³, and 32 fields were a limit
  (the Ball machine's `knob`). Three loops each did the same work again for each field, and each does
  it once now, with the same verdicts:
  - **What the holders handed escapes once for each use** (`flowStored`, its `answered`). Where a
    function that the walk does not follow renews a cell with the answer of a function it was
    handed, or of one held in a value (an `answer` or `held` source), what every holder up the
    chain of uses handed and what the code captured escape at the use's point (§13). That set does
    not depend on the source, and an escape again of the same values at the same point notes
    nothing new (the shares it notes are made later, `flushShare`): one escape for each use
    (`flowRenews`, the store of a capture's renewal), not one for each location renewed.
  - **A probe's contents are indexed as a write's** (`finishProbes`, `indexWrite`): the later reads
    after a probe of more than 32 atoms look each atom up (*A write of more than 32 atoms is
    indexed*), and do not compare it with each atom of the contents.
  - **A later read of what a supply's own function answers** (`Floor.sole`, `Floor.rest`). A supply
    of a function's slot is judged as a write that does not count the function's own answer as a
    holder (`skip_answer`): no test reads the base of that answer then (`rootReach`, `atomsReach`).
    A floor that took in the base of one answer alone keeps the floor without it too, and a pair of
    that supply reads that one (`Floor.readAt`); a floor that took in the bases of two answers or
    more is read whole. So the n supplies of a record's slots against a later read of the renewed
    record, whose atoms are of the answer, are passed over by the floor, n units, and not walked,
    n² each.
  - **A function's answer is read at the caller's part of a callee's wide location**
    (`SrcState.answer_exact`, `ownAnswerDi`; §3.4). A callee that does not cast (`casts`, and no
    argument that casts, `argsCast`) cannot take a value at a type variable apart, so the answer of a
    function it is handed is at a caller location below the wide one as it is, each part at its
    place: the location reads the entries of the answer's root at its part (the labels of the
    caller's location below the callee's, `suffix`), or above it, and every entry the cover finds
    where none is. Before, each of the n slots of the renewed record held all n entries of the
    answer, and the supplies and the later reads that followed cost n² and n³. An answer with an
    entry at a label of a cycle's deep level or of a member is read whole: one place there stands for
    every level, so an entry of one level can be at the caller's part of another (the refusals of
    `SanitiserNeedLevel` at 41:15 rest on it). Where an entry has a part below the callee's location,
    the run depends on the caller's location, so no other location of the call's result takes it
    (`SharedRun`, `part_read`); where none has, every location reads the same entries and the run is
    shared. A parameter's source is not read so: a function the callee runs can answer
    another part of the argument at a place, which its own answer's entries hold, as they do here.
    *Amended 2027-01-01 (#3209):* at a part that no label of a cycle's deep level or of a member
    names, "at its part, or above it" reads an entry above the part only where that entry is wide
    (it holds every cell below it), and an entry below the part only where the caller's location is
    wide (its own locations below are not asked apart); an entry at the part is read as before. The
    caller's location asks the cells at its own place: an entry of the answer above it that is not
    wide holds one object of its own place (a list, not its elements), and one below it holds cells
    that the caller's own locations below ask for. This rests on a fact of every layout (`Loc`): a location that is not wide has locations of its own at every place below it that holds a cell, since a layout that would overflow is one wide root, and a cycle's and a member's labels are read whole. Where no entry is kept, every entry the cover
    finds is read, as before. Before, `List.map xs func` read at `List (List b)` held the callback's
    list and its elements at both `[*]` and `[*][*]`, so `List.concatMap rows λr → r.tags` answered
    the rows' tag lists as its elements, a view's `String.join` of it let them escape, and `update`'s
    push onto a row's tags was refused at the entry (`browser/inline/ConcatMapTagsView`; the live
    twin `run/ConcatMapKeepsListLive`, whose callback answers the list itself, stays refused).
  *The helper over 24, 32, 64, 128 and 256 fields, in units of the walk of `knob` (a budget of about
  1.4 million): before, 1.31, 2.97, 22.5 and 175.9 million (with no budget; 32 fields on were a
  limit); after, 0.053, 0.072, 0.158, 0.420 and 1.262 million, 5.8 ms at 256 (ReleaseFast). What is left is quadratic, small: the
  park moment of the cell (`publishMoments`), the slots of the draft (`argEntries`), the leaves of
  each slot (`leavesOwn`); 384 fields are still a limit.*
- **A run keeps each name of a cell once** (*added 2026-12-11*, #2962; `uniqueTail`, `nameCovers`).
  Two atoms of a run that differ only in the times at which their names became old (`Atom.dead`, and
  `Atom.ren` while a probe is judged) are one atom for every test but `isOld`, which reads each as a
  holder of its cell for the writes after its time (§5.1). Of the two, the one that is old for no write
  the other is not old for (no time at all, else the earlier one, at `dead` and at `ren` both) is a
  holder wherever the other is, so a run keeps it alone, at the place of the first of the two; of two
  that neither covers, both stay. Every test over a run asks whether one atom of it does something, and
  reads `dead` and `ren` only through `isOld` or the earliest `dead` of the run (`runReaches`), which
  the kept atom gives as the two did: each verdict is the one the whole run gives, and only the work
  changes. A safe build checks that a version entry holds its old names before their repeats go
  (`checkOldNames`). Two readers see the run itself, and neither loses a verdict: the writers' fixed point
  (§13 item 12, `runWritersFix`; withdrawn 2026-12-30 with item 12, #3341) compares the states of the cells name by name, so it can take a round
  more or fewer to settle, and each round is judged as before (`run/CellFixedPointRunsLive` and
  `run/CellOneCellTwoPlacesLive` run a writer once or twice more, each of its writes judged as the earlier
  runs' were); and a handle a callee answers is followed only where its entry holds one atom
  (`cellResult`), which two names of one fresh handle are, since they are one handle. *Before, a value read through a chain of calls that each write it in one arm and
  answer it as it was in another held each cell once for each later write that made its name old
  (`r₂ = Maybe.withDefault (Maybe.map k (bump r₁ _)) r₁`, §6 rule 7, *A callee's arms*): the n-th
  line's value held about n²/2 atoms, and 120 lines took 4 s (`test-perf`).*
  *Amended 2026-12-18 (#3024): the repeats of a callee's paths go path by path.* A renewal through a
  callee's paths (§13 item 13, `renewHandleOf`) keeps the run of each path once (`uniqueThin`) before
  it joins them (`tagPaths`). Where one path names a cell under an old name (a location the callee
  writes and leaves in the cell, `oldNames`) and under a live name beside it (an arm that stores a part
  of a holder of the same loan back as it is), the live name covers the old one and the path keeps it
  alone: the location holds the cell at every time, the pessimistic side, as this rule says. The check
  ran on the joined run, after each path's repeats had gone, found no old name, and a safe build
  stopped where a release build went on and refused (`e0 = ( Ref.get c, 0 )`, `q1 = e0.0` and a local
  recursive function that stores `List.push q1 7` in one arm and `e0.0` in the other; also with a
  record's field, a `Maybe` or a `Result` read with `?`, and a cell the function made, blind round IW).
  So **the check runs where the repeats go first: on each path's run before its own repeats go**, and
  on the whole location for a name made old after the join (a played moment's `after`). No verdict
  changes (`run/RenewPathsOldNameCovered` and its live twin).
  *Amended 2026-12-22 (#3058): the repeats can go inside the entry's own expansion.* An escape of a
  part of the run in work removes that part's repeats in place (`escapeOnly`): the answer of a
  function a holder hands a known function, which the function also stores (`answerSrcs`), escapes
  where it is read, and that part can hold a written location's old name and, from the lost answer of
  the same expansion, a live name of the same cell. The live name covers the old one and takes its
  place, as this rule says, before the call's check (`applyAt`) reads the entry. So a check placed
  before the entry's own repeats go is not before every repeat that goes, and the check states what
  the rule keeps instead: **a version entry holds an old name, or a name of its cell that covers the
  first name the write made old** (`SrcState.old_first`, `checkOldNames`; a held function's lost
  answer that the walk reads again from its memo gives the place of that name in the memo,
  `held_lost`'s `first`). The cell then has a holder at every time, the pessimistic side. A safe build
  panicked where a release build refused (`fa g = comp (Maybe.withDefault Nothing g) g`, a local
  `lf pw = (_ = fa pw; h = pw y; _ = v.f h; h)` and `apply lf (apply (if c then λq → List.push q 1
  else λq → List.push q 2) _)`; also with `twice J _`, `Result.withDefault (Err 1) g`, `Maybe.withDefault
  (List.head []) g` and a cell's arms, blind round KC). No verdict changes
  (`run/OldNameCoveredInEscape` and its twins).
- **A run keeps few readings of a name** (*added 2026-12-12*, #2965; `fewReadings`, `ReadGroup`,
  `ReadClass`). Atoms that differ only in the roots they were read through (`via`, `via_path`,
  `via_e`, `via2`, `via2_e`) and in the times their names became old are **readings** of one name. In a
  chain of value-giving `if`s that each write the value in one arm and answer it as it was in the
  other (`e₂ = if c then List.push e₁ 1 else e₁`, or a record update), the n-th line's value reached
  each older name through each later version on some way, and its runs held a reading for each pair
  of them: about n³/3 atoms, and the budget refused a safe module of 40 such lines (20 of records).
  The roots are read by the duplicate tests alone (§4.4: `viaApart`, and `runsShare`, which answers
  as the test in pairs), and each asks whether some atom of one run is one cell with an atom `y` of
  another: a reading is apart from `y` only where `y` was read through the reading's own `via`, or
  through its own `via2` at another entry, and `y` has one of each. So a run of 32 atoms or more that a
  join, a version or a call's answer gathers (`uniqueThin`: where one name comes in by many ways)
  keeps, of the readings of a name:
  - where no pair of roots meets each reading at one of its two roots, a few **witnesses**: the first
    reading and, for each of its two roots, one or two readings that no pair meeting the first one at
    that root meets too (`ReadCase`). Whatever `y` is, one witness is not apart from it, as one
    reading of the name was not;
  - else, of the readings read last through one part of one root (one `via2` and `via2_e`, a
    `ReadClass`, each apart from the same atoms by that root), the first and one whose `via` is
    another root (or the first alone where it was read through no root): `y` has one `via`, so one
    of the two is apart from `y` by its `via` only where every reading of the class is (of the first
    four classes of a name; a reading of another class is kept);
  - the readings that no other covers in time (`nameCovers`, as above), which the tests that read
    times (`isOld`, `runReaches`) read, and which read no root;
  - one reading of the highest ground (`ownGround`, the line's ground, §5.2), one old name (§9's
    check of a version's old names), and three readings at least where the name had three: a run
    never goes below three atoms where it had more, so the one reader that counts the atoms of an
    entry (`cellResult`, a handle of one atom) reads it as before.

  Every test over the run gives the answer the whole run gives, and only the work changes; a name with
  more than eight readings that no other covers in time keeps every reading. The readings are grouped
  by context too (`readKey`), so a walk that tags no context keeps others; the walks of §9's checks tag
  as the step does. A root that copies the run later (`copyAtoms`) gives each kept reading its own
  `via2`, and a reading of no `via` its `via` too, so the kept readings can then be apart from a `y`
  that a dropped reading is not apart from (code reader CR36's U1, #2972). That answer is not wrong,
  for two reasons. *Corrected 2026-12-22 (#2973, code reader CR37's U1′): this text said that every
  reading of a name is a reading of one cell. That is false for the name of a summary location (the
  elements of a list of lists): two readings of it through two entries of a linear root are two cells
  (§4.4, "Two readings through a later root").* (1) A group thinned to a reading with no `via` keeps a
  reading of the whole name, and a later `copyAtoms` copies the whole run to one path of the later
  root, so every dropped reading is at that path too, and is apart from each `y` at a path that is not
  comparable with it. (2) Every other thinned group or class keeps two readings with two different
  `via`s (or one with no `via`, which becomes the later root), and a `y` matches at most one `via`, so
  one kept reading stays not apart from it. A root is made once, so a run is never copied through its
  own first root again. The test of a shared cell asks for one reading that is not apart; fewer
  readings can only answer it no where all of them are apart, and by (1) and (2) each such no is true
  (`Frame.fewIn`, `ReadGroup`, `ReadClass`, `ReadCase`, `copyAtoms`). With the two rules above
  (*A join is walked once*, *The later reads of a write walk each value once*), *the chain of 40 lists
  checks in 8 ms and is accepted, of 160 in 134 ms, and of 40 records in 97 ms (ReleaseFast); before,
  a chain of 40 lists or 20 records passed the budget (`test-perf`). A chain of 80 records or more
  still passes it (#2971).*

  *Amended 2026-12-29 (#3343): one pass keeps the names and the readings.* Two names of one cell
  (*A run keeps each name of a cell once*) are two readings of one name, so the run that `uniqueThin`
  thins, and each arm's run that `uniqueJoin` reads alone, is read once, by the table of the groups
  of readings (`readKey`): the name of an atom's cell that `uniqueTail` compares it with is the first
  of its group's atoms that stay which is a name of that cell. A group of at most three such atoms
  links them in their order and reads them; from its fourth on, its atoms are looked up by their
  names (`nameKey`) in `uniqueTail`'s table, which gets the group's first atoms in their order when
  the fourth comes. So the pass keeps what `uniqueTail` keeps, and leaves the group of each atom that
  stays and the count of each group, which is what `fewReadings` reads first, in its order: a group is
  made at its first atom, which stays. The readings above leave out a reading only of a name that has
  four or more, since a name keeps three at least, so where no group has four the run is kept as the
  pass left it; else it is thinned as above (`Frame.thinIn`, `Frame.fewThin`). The pass counts what
  `uniqueTail` counts, 1 unit and a lookup for each atom, and the thinning its own (a look at the
  classes and a step of the group for each reading of a group of two or more); `fewReadings`' lookup
  for each atom is not done, and a lookup by name, at most one for each atom of a run, is not
  counted. The table of groups and its lists grow with the atoms that stay, so they hold what
  `fewReadings` made for the run that stays, and count toward the bytes of the walk so (*What is
  counted*); `uniqueTail`'s table is made, and counts, only where a group has four. Of a run that
  keeps fewer than 32 atoms `fewReadings` made nothing, and the table and lists it now has, under 1 KB,
  are not counted. So neither the units nor the bytes counted for a run grow. No verdict changes,
  and a safe build compares the pass with the two passes (§9). *Before, `fewReadings` counted a
  lookup for each atom of each such run of 32 atoms or more again, and left out no atom on any chain of
  #3298's forms (lane runs434, #3313): on 128 lines of `Result` helpers 1 579 runs of 0.72 M atoms,
  6.44 M units of 50.43 M; on 128 lines of `Maybe.withDefault (Maybe.map …)` 22 414 runs of 2.67 M atoms. No
  group of those runs had four readings. A first version stopped the pass at a group's fourth atom and
  read the run again by the two passes: on the chains of #2965 the pass stopped at each run it read.*
- **A call reads each location of an operand once for all the locations that it writes**
  (`Frame.otherLeaves`; #2567). Each write of a call is tested against each other location of each
  operand (§5, test 2), and the test read that location's atoms again for each write: a callee that
  writes `w` locations of an argument of `w` locations read `w²` of them, in each round of a recursive
  group. *A loop over a `case` of 14 constructors with two lists each, `loop t k = if k ≤ 0 then t else
  loop (step t) (k - 1)`, took 14 rounds of 28 × 28 reads and passed its budget.* While the writes of
  one call are judged, the walk makes no value and changes no entry of a root, and each of these writes
  is judged in one context and at one time (`judge_ctx`, `judge_at`). So the atoms of a location are
  the same for each of them: the first read is kept until the call's last write is judged, and each
  later read copies it, 1 unit and 1 for each atom, and never more units than the first read cost. A
  call that writes one location keeps nothing: it reads each other location once. A read that walks a function value or a value of
  no claim is not kept (what it holds can grow while the walk runs), and neither is a read under a set
  of the callee's paths (§13 item 13). A safe build reads the location again at the first 256 copies
  of a call, and the two agree (§9). What stays: the rounds (a write no longer passes each other
  location: the next rule). A
  group of `n` constructors takes `n` rounds where `n` is even and `2n` where it is odd, so the loop
  above is judged at 11, 12, 14 and 16 constructors, and passes its budget at 13, 15 and from 17 on
  (before: judged up to 10 and at 12). With the three rules below (#2535) it is judged at 18 and 20
  too, and passes its budget at each odd size from 13 on and from 22 on.
- **A write passes only the kept reads that have an atom at a root and entry of it**
  (`Frame.ApartIndex`; #2535). Two atoms are one cell only at one root and one entry (`overlap`), so a
  kept read of another location that has no atom there reaches no written cell, whatever its old
  names, its contexts and its paths. A call that writes 4 locations or more keeps an index of its kept
  reads: for each root and entry, the kept reads that have an atom there, old names too. A write marks
  the kept reads at the root and entry of each of its atoms (`markWrite`). From the second write of an
  operand on, `otherReaches` passes only the kept reads that the write marked and the locations of
  the operand that have no kept read yet (`apartFew`): 2 units for each one passed, as in the scan of
  every location, and 1 for a location that has a kept read now and leaves that list. It passes them in
  the order of the operand's map, as the scan does, so the first location that reaches is the one
  that the scan finds, with no more work before it. The units that a write counts for them are at
  most what the scan of every location cost (`chargeIn`). A kept read
  that the write did not mark is not read, not copied and not compared, and costs nothing. The work
  of the index (4 units for a lookup, 1 for each kept read that a write passes in it) is a debt, and
  each such write pays of it up to what the scan of every location of the operand cost before. So
  no write costs more than before, and each unit is work that the walk did. Three things are
  tested as before: a location whose read has the answer of a function parameter, which holds the
  cells of its base too and has no place in the index; every location, for a write that passes more
  than four kept reads in the index for each one that the call has; and a location whose read the
  call does not keep. Before, a call tested each written location against each other location of its
  operands: a copy of the kept read, a unit for each atom, and a lookup for each atom that is not an
  old name; and the atoms of a location grow with each call that gave the value a new name. A record
  of 250 fields passed through 10 calls of a function that writes each field made 622 500 pairs at
  about 45 units: 28 of the 38.0 million units that the walk of the caller needed, and 1.3 million
  more for the scans of every location. A function that pushes onto each of the `n` list fields of a
  new record is judged up to 500 fields (before: up to 229).
- **The runs of a root that are all old names are tested in one step** (`Frame.runsReach`; #2535). A
  later read of a root that the frame made tests each run of the root against the write (§5, test 4).
  A run whose atoms are all old names for the write in judgement reaches nothing, and that is known
  from the run's lowest `dead`: a step (`runReaches`). The list of a root's runs keeps the lowest of
  those over all its runs (`RunEntries.low`), once each run has its fact. While the write in judgement
  is not later than it, no run of the root reaches, and the test of them all costs one unit. Before,
  it cost one unit for each run and one more for each entry of the list: the record of 250 fields
  through 10 calls made 13 490 such tests of 250 runs, 6.7 million units.
- **A read of a part of a root tests the runs of the part's own entries by its map**
  (`Frame.runsReach`; #2534). A read of a part of a root that the frame made tests the runs of the
  entries below the part (§4.1). The scan of the root's list of runs for those entries cost one unit
  for each run of the root, and one more for each location of the part. Where the part has fewer
  locations than the root has runs, the entries that the part names come from its map, in the order
  of the root's layout, so the first that reaches is the one that the scan finds: 2 units for each
  location of the part, and the list is not scanned. A record of 500 lists, each pushed by one
  update: its caller reads one field of the result after each of 999 writes, 1.0 of the 1.64 million
  units of its walk; it needs 0.64 million now. At 600 fields the caller passed its budget, and it
  needs 0.78 million.
- **A later read that its root's facts settle is no step** (`Frame.useSettled`; #2535, #2534). Each
  pair of a write and a later read is a step, and so is the walk of the read (`reach`) and each entry
  of a masked read (`refReaches`). A read of a part of one root needs no walk where the root has no run
  to test. That is a root that the frame did not make (a parameter, a capture, a new cell; not an
  answer, which holds its base too). For a read of the whole part it is also a root that the frame
  made whose list of runs is made and each of them is an old name for the write, as in the rule
  above. Then the first test of `rootReach` (the write's atoms of that root against the part's path,
  `rootDirect`), or the test of each entry of a masked read (`entryReaches`), is the whole answer of
  the walk: the read reaches a cell of the write, or it does not. A pair that reaches goes on as a
  pair that the walk found (the read is read first, or the write is refused). The cost of a settled
  pair is those tests, as the walk counts them, with no step, and:
  - **1 unit** where the read is of the whole part and the write has no atom of the read's root (the
    scan of the write says so). This is the rule as #2535 made it: the record of 250 fields through 10
    calls made 13 500 such pairs, 0.86 million units at two steps each, and with the three rules of
    #2535 the walk of its caller needs 1.4 million units and earns 2.19 million.
  - **12 units** where the write has an atom of the read's root, and for a masked read, which counts
    **8 units more for each entry** of its mask that is tested (#2534, the owner's decision of
    2026-11-28: *make the pair cheaper, and keep the units proportional to the work*). The 12 and the
    8 are measures against the module's cap, which is sized for about 1.6 s of work on the gates'
    compiler (12 ns for a unit). A module of functions that each push onto 1 000 list fields of a
    parameter spends that cap on such pairs: with 8 units for a pair it took 1.8 to 1.9 s on that
    compiler, and with 12 it takes 1.4 to 1.5 s (ReleaseFast: 0.21 to 0.22 s). A walk at the cap of
    one declaration takes 0.4 to 0.6 s (ReleaseFast: 55 to 86 ms); it took 0.2 to 0.5 s (30 to 57 ms)
    when such a pair was two steps and more. With no price for an entry, a masked read of 2 000
    entries cost 3 units for each where the walk counted 35, and a module of five functions that
    hand a record of 1 000 read fields to a reader 25 times after 180 pushes spent the cap in 0.7 s
    on ReleaseFast (the review of PR #2754). A module of such functions took 1.8 s on the gates'
    compiler with 4 units for an entry and 1.6 s with 6; with 8 it takes 1.3 s (ReleaseFast:
    0.28 s), about what the pairs of a read whole take.
  - **what the walk counted** where the read reaches a cell of the write: a step for the pair, and a
    step for the walk of a read whole or for each entry of a masked read that was tested. Nothing
    but those steps counts the work that follows such a pair, where the read is read first (§11;
    #2762). With 12 units for it, about 5 times more of that work fitted a budget: one function with
    100 record updates and 1 000 later reads of the written field was a limit in 0.2 s and became
    judged in 3.4 s on ReleaseFast (the review of PR #2754). That work was square in the rows then;
    it is linear since #2762, and the pairs of that program that do not reach are cheaper, so it is
    judged in 0.14 s.

  So no pair costs more than it did, and a safe build holds that for each pair that it walks again
  (§9). A function that pushes onto each of 1 000 list fields of a parameter makes 999 000 such
  pairs: its walk needed 68.6 million units and needs 20.7 million, under the cap of 33.5 million for
  one declaration. A function that updates each of 80 records of a parameter with a helper that
  writes their 30 fields needed 35.1 million and needs 26.0 million.
  *What stays:* a record update tests each slot that it writes against each new field value (§5,
  test 2), a step for each: a function that pushes onto each of `n` list fields in one update is
  judged at 700 fields and passes the cap of its declaration at 800 (before: judged at 500, a limit
  at 600). A chain of `n` writes in a straight line, each read by the next, is a pair for each two of
  them, with a walk of the runs of a name that the frame made: no rule here changes it (a limit at
  1 000 pushes).
- **The rows of the reads that are read first are placed by lookups** (`Frame.hoistsApart`,
  `Frame.runsBefore`; #2762). A later read of a written field that the lowering reads first is a row
  for each pair of a write and such a read (§11 item 10). The test that the rows of one chain stand
  apart asked, for each field read of the chain of each row, whether that read is among the rows, by a
  scan of the list of all rows, with one unit for a scan of any length. And the test that the write
  runs before the read copied the operands of their nearest common instruction, the whole block, for
  each pair, and counted nothing. So `n` rows cost n² and counted 64 units each: 100 updates and 2 000
  reads, 200 000 rows, were judged in 2.7 s on ReleaseFast and 109 s on the gates' compiler. The
  first is a mark in a column of the instructions from the lowest read of the rows to the highest,
  and the second reads the first place of an instruction among its parent's operands from a column
  of the declaration's own instructions, made with the parents of the body's instructions. No unit
  moved, and no row: the walk of that program takes 51 ms on ReleaseFast (before: 2.6 s), and
  100 000 rows 31 ms (0.66 s).
- **The read of one location's leaves is one call** (`Frame.leaves`; #2746). `leaves` reads one
  location of a value, and for a value of the walk (a part of a root, a construction, a join) it hands
  the read to `leavesOwn`. Each of the two counted a call, so each such read cost 64 units. Now `leaves`
  counts a call only where it does the read itself (a closure, a value of no claim). No answer
  changes, and each walk counts at most the units that it counted. **The bound of what a walk holds
  does not read the units** (*What a walk holds has a bound of its own*, below; #2847), so a walk
  that counts fewer units has the same room. Before #2847 that bound was the units that the walk
  had counted and 2^20, and its test ran at each 512th call: the adversarial review of this change
  made programs that were judged and became a limit with one call less for each read (600 empty
  lists of a wide type after the chain). They are a test. A record of 250 list fields that
  goes through ten calls of a function that pushes onto each field (`init n ▷ step ▷ … ▷ step`) made
  15 500 such reads in the walk of the caller, 496 000 of its 2.90 million units, and passed its
  budget of 2.54 million; it needs 2.40 million now and is judged. The same chain with a name for
  each version was judged before: its walk does the same work, and the names earn 1.5 million units
  more. *What stays: the reads themselves. The caller reads each of the 500 locations of the record
  21 times (`allLeaves`), and the chain passes its budget from about 270 fields.*
- **The state of a cell is made of its different atoms before it is put in order** (`Frame.cellAtoms`;
  #2711). *Withdrawn 2026-12-30 (#3341), with §13 item 12: no frame follows a cell (§13 item 14).* The writers of a cell run to a fixed point at each switch point (§13 item 12, *A run of a
  writer*), and between two runs the state of each cell is read again: the atoms of its latest
  version at each location, each once, in one order, so that two states are compared as bytes. A
  version that many runs made names each cell many times, and the state sorted every atom and
  then dropped the repeats: 60 fibers that each turn the two lists of one cell gave 4 600 atoms at
  a time, 75 of them different, and the sort was three quarters of the instructions of the walk,
  where a unit counts each atom once. The repeats go first now, in one pass (a hash table of the
  module, whose lookups are not counted: the atom's one unit stays), and the sort, the same stable
  sort, is of the atoms that stay. The state is the same list, and no unit moves. That walk spends
  its whole budget and is a limit: it took 1.2 s on ReleaseFast and 7.3 s on the gates' compiler,
  and takes 0.5 s and 4.5 s. The state of a cell that fibers only read has no repeat; it comes
  almost in order, which the stable sort merges cheaply, and it costs what it cost and the pass:
  60 cells of 40 lists that fibers only read went from 111 ms to 122 ms, the most that was
  measured.
- **The parents of a body's instructions are a column of the declaration, and a captured path reads
  it too** (`Frame.ensureParents`, `Frame.boundBefore`; #2769). A frame that asks where an instruction
  of its body is (a read that is read first, a captured field path, a constant that is read once,
  markup in an arm) makes the parent of each instruction of the body once. That column was as long
  as the module's instructions, for each frame that asked, with nothing counted for its fill: 1 500
  declarations with two rows each in a module of a million instructions took 3.9 s on the gates'
  compiler, and take 0.55 s. The column, and the column of places beside it (#2762), are as long as
  the declaration's own instructions; an operand outside them makes them grow. And the test that a
  local is bound where an update runs, for a field path that a closure captures (§6 rule 3), copied
  the operands of the block for each such path; it reads the two places from the column. No unit
  moved, and no row. What stays: the frame of a closure makes its own two columns, as long as its
  declaration's instructions, so one declaration with many closures that each ask pays for each of
  them, and no unit counts the fill (#2843): 4 000 such closures in one function take 0.78 s and
  1.6 GB, before this change and after it.
- **A limit in the dump.** `dump --stage=ownership` counts each `limit` line of a module as one pending
  demand, in the module's `demands` line and in the `total` line, and keeps the `limits` line
  (`Enforce.writeReport`; #2567). The walk that passed the limit judged no write, and a build of the
  program stops on it. *Before, a total of `pending 0, rejected 0` stood beside `limits 1`, and read as
  a program that a build accepts.*
- **`flow` follows every use, at any depth.** Before report 169 a use deeper than 16 went to the
  `top` use and the depth started again at 0, so the bound bounded nothing, and the use's supplies never
  escaped: a list handed down 18 closures to one that kept it was written in place. A walk is bounded by
  the two rules above and the limit below, not by a depth.
- **One declaration does at most what its own instructions earn, and never more than
  `Check.max_walk_steps` units of work** (134 217 728, 2²⁷; *amended 2026-12-31*, below), **over all of its walks**: one budget for each
  declaration (`Mod.declBudget`, `Mod.decl_steps`), which every loop that no memo bounds counts
  against. The location table's work counts against the module alone: the table keeps what it built for
  every declaration, so which declaration builds a layout or a projection first depends on their order
  (the review of research report 138). The budget of each declaration is made before any walk. It earns
  (research report 138):
  - **1 048 576 units** (`decl_floor`), whatever its size;
  - **what its instructions earn** (`Mod.earnedUnits`, below): 32 768 for each that a walk evaluates,
    128 for each of a literal or a type, and the pairs of the lists of its literals;
  - **128 units for each entry of the layout of each instruction that a walk evaluates**
    (`layout_units`): a walk of a value visits each entry of its layout a few times, a call each, and
    the duplicate test groups each of its cells (`runsShare`). `f p = p` over nested pairs of 4 096
    lists took 52 units for each entry of its two instructions; a list of 45 references to nested pairs
    of 2 048 lists, 41; a list of 45 calls of a function over them, 270.

  It depends on the declaration's own instructions alone, so it is the same at any `--jobs` and in any
  order. *Before research report 138 the budget was pooled over the module, so what one declaration
  earned another spent: dense lines of cheap references paid for a function whose walk cost the square
  of its layout.* Past it, the limit line names the declaration's own budget ("the walk took more than
  `N` units of work (what the declaration earns)"), or `max_walk_steps` when that is its budget. Two
  kinds of thing count:
  - **a call, 32 units** (`Check.call_units`: about what a call costs beside the loops inside it, so the
    budget is about a million calls; `Frame.tick`): each expression the walk evaluates (`eval`; past
    the budget the walk goes no deeper, and a write it did not reach has no line, so it is not
    authorised); each call of `flow`, `resolve`, `answerOf`, `answerOfCode`, `leaves`, `leavesOwn`,
    `reach`, `partsOf`, `ownSupply`, `answerOwn` and `expandSrcs` (a `leaves` that hands its read to
    `leavesOwn` counts with it: the read of one location is one call, #2746); each pair of a write and an escape
    (`demand`) and of a write and a later read (`finishDemands`; but a later read that its root's
    facts settle is no step, below); in the entry (`entryCall`, rule 13),
    each entry of the contract's answer that a model location meets and each model location that a
    parameter entry meets (`meetsOf`), and each step of the taking away;
  - **an element visited, 1 unit** (`Frame.charge`): each atom compared in a test of two runs of atoms
    (`overlapAny`, `dupOverlap`, `atomsReach`; an old name, which is compared with nothing, is 1), each
    pair of entries that `deriveLinear` tests, each part of a construction that a walk of values or a
    projection visits, each part a record update copies, each atom of a run that `uniqueTail` makes
    unique (and a lookup, 4 units, for each atom of a run of more than 16, which it keeps in a hash
    set), each atom copied out of a run (`copyAtoms`), out of the memo of the walks of values or into
    it (`leafKeep`), each entry of a call map read (`argEntries`), and each atom of a target that
    `rootReach` compares a part of a root with and each entry of the part and of the root it scans; each part of a construction that a
    walk of values goes into is 4 units (`Loc.lookup_units`, the units of a lookup in a hash table: it
    looks up its projection); each location of
    a frame's result, each pair of locations of a written operand and another that are compared
    (`otherReaches`), and each pair of two parts of one location (`expandSrcs`);
  - **a scan, 1 unit and one for each four words** (`Loc.scanUnits`): the scans
    of a contract's flags (`applyAt`, `readBy`, `otherReaches`, `keepsOwn`, `writesOwn`) and of a
    layout or an answer's layout for one location (`selfAtoms`, `readSelf`, `newItem`, `answerOwn`,
    `answerOfCode`, `ownAnswer`, `DraftSink.answer`), each entry of a call map that `readBy` or
    `otherReaches` walks, 1 unit, and an index of two layouts (`meetIndex`, `coverHits`), twice its two
    layouts, once for each frame; the climb of a path to the depth of another, 1 unit for each four
    steps beyond the test it is part of (`Frame.comparable`, `Frame.pathPrefix`: a path into a
    recursive type is as deep as the chain of projections that made it, so one test of two atoms can
    climb hundreds of steps). A projection of a part of a root is a lookup (`project`), and a
    projection of a join is a lookup, and a call where the join's part is made (below).

  Every round of the declaration's recursive group (`solveGroup`, rule 9) and of a group of its local
  functions (`solveCodes`) counts too: the rounds walk again and keep counting; they do not start the
  count again.

  *Amended 2026-12-31 (#3298, the owner's decision): `max_walk_steps` is 2²⁷, where it was 2²⁵.* A
  chain of `n` lines that each hand the record of the line before to a helper that writes it and
  match its answer (`b₂ = case apply b₁ k of Ok nb → nb; Err p → { b₁ | log = List.push b₁.log p }`)
  costs about n² units: each later read is tested against each write before it (§8.1). The owner
  took that cost for such chains, and a budget that judges 200 lines of them in about a second. At
  2²⁵ each of the four forms of `test-perf` (a `Result`, a `Maybe`, helpers of another module, a
  page's `update`) was a limit from about 110 lines. With the cuts of this date (*The escapes of a
  write are read by its roots*, *The test that a value's parts are apart is made once*), 200 lines
  of each cost 96 to 102 million units and are judged: about 1.0 s of the checker on a loaded
  machine and 0.7 s on a quiet one (ReleaseFast, LLVM), with 208 MB held. The walk of such a chain
  holds about n² atoms too, so from about 225 lines it passes `held_limit` (2²⁸ bytes, unchanged)
  before it passes the units: 400 lines are a limit in about 0.95 s, at a peak of 310 MB of memory. A declaration that
  passed 2²⁵ before passes 2²⁷ at four times the work, so a walk that ends at its budget takes up to
  four times as long to end; `module_cap` is 2²⁷ as before, so a module never does more work than
  it did.

- **One module does at most `Check.moduleBudget` units of work: 65 536 (`module_floor`), what its
  instructions earn** (`Mod.earnedUnits`), **`decl_floor` for each value declaration and what the layouts of
  each walked declaration earn** (`Mod.declBudget`), **and never more than 134 217 728 (2²⁷,
  `Check.module_cap`)**: the sum of its declarations' budgets and the work of its types, with the cap as
  a backstop. An instruction earns for what its walks can cost, not for its tokens (research report 136):
  - **each instruction that a walk evaluates, 32 768 units** (`inst_units`, a thousand calls): a
    reference, a call, a binding, a pattern, a `case` and its arms, a function, a record update, a
    markup site, a list built of anything but literals. At 8 192, `NotesApp.viewSidebar` and
    `Ui.Html.map` would pass their budgets (research report 138 §4);
  - **each instruction of a literal, 128 units** (`literal_units`, four calls), and **2 units for each
    pair of two lists of literals that a construction brings together** (`pair_units`), whether or not
    the construction is a literal itself (`[ first, [ 0, 1 ], [ 1, 2 ], … ]`). A literal is a number, a character, a string, `⊤`, a
    constructor, a negated number (`-1`, a call of `Basics.negate`, and the reference to it), and a
    tuple, a list, a record or a constructor applied whose elements are all literals. Its walk
    evaluates each of its instructions once: a list of numbers took 32 units for each and a tuple
    nested 511 deep 80. A list in a literal is a cell, and the walk tests each pair of the cells of a
    value (`deriveLinear`): a literal of `n` fresh lists took about n²/2 + 142·n units;
  - **each instruction of a type or of a schema's plan, 128 units** (`type_units`): no walk evaluates
    one, and the location table counts the places and layouts built for it (an annotation nested 511
    deep took 48 units for each).

  *Before, a module earned 16 384 units for each token of its source, so a literal earned far more than
  its walk could cost and the functions beside it spent the rest: six modules of 200 lines, each with a
  literal of 9 000 numbers on one line and 30 functions `f p = p` over nested pairs of 4 096 lists,
  took 5.7 s of the checker at `--jobs=1` (research report 135 §8); each module now reaches its own budget at
  its first such function.*

  **The bound in time** (research report 138 §5). A declaration spends only what it earns, so a line
  pays for itself: its instructions, and the layouts they walk. An instruction that a walk evaluates
  earns at most 32 768 + 128 · 4 096 units (a layout has at most 4 096 entries, `Loc.max_layout_entries`),
  about 1.6 ms at 3 ns a unit (ReleaseFast); one of three to five over small types, the common case,
  earns 0.1 to 0.2 ms with the floor shared over its declaration. A declaration never does more than
  2²⁷ units (2²⁵ before 2026-12-31, below) and a module never more than 2²⁷ (0.3 s at the 2.2 ns a unit measured there, ReleaseFast).
  The walks that the budget pays for are about linear in what they earn for (*The duplicate test*,
  below), so the shapes of research reports 135 and 136 are accepted, at 0.06 to 0.13 s of the checker for a
  thousand lines at `--jobs=1` (ReleaseFast, LLVM). The slowest found, functions that each build a list of
  45 calls of a function over nested pairs of 2 048 lists, reach the module's cap: 1.4 s for a thousand
  lines as generated, each list on one line.

  Every unit that a
  declaration counts counts against its module too
  (`Mod.module_units`), and so does the work of the module's location table (`Loc.Table.units`): each
  step that the visit of a layout takes and each step of the path that a projection follows for each
  entry (`abstractPath`), each a lookup; each label of a layout of an imported contract that the
  module reads, a lookup (`Contract.Reader`: an entry shares the prefix of its labels with the entry
  before it, and only the rest is looked up); each entry that a layout adds, each entry of a
  projection, a path and a call map that the table builds, and each location that the search of a
  call map climbs; and each place and step that the place graph adds for a type the module names,
  32 units (`Mod.chargePlaces`: `own2`'s adapter takes about as long for one as a call of a walk).
  A scan or a copy of a run of words (the path of an entry, the places on a path
  through a cycle, the climb of a location to its root) is one unit and one for each four words
  (`scanUnits`). `Mod.overBudget` tests the two budgets together at each
  count. A memo entry of the table is built whole, and a loop that has begun ends its pass, so a
  module passes its budget by at most one such piece of work: a call map of two layouts of 4 096
  entries, or one pass over the entries of one layout, about 2²⁴ units.

  Four loops cost their answer and not the product of two layouts (research report 130): the walk of
  a construction reads the rank of each entry asked once, and each part reads its own entries
  (`leavesOwnWalk`); a value read through another layout marks the entries asked (`leavesSet`); a
  set of more than 32 entries tests its members in one step (`Entries`); and the tests of pairs of
  locations for a cell that both hold pair only locations that hold an atom (`finish`,
  `operandLeaves`, `runsApart`): a pair with an empty location compared nothing and cost nothing,
  and 4 096 empty locations were 8 million such pairs in each walk. Each gives the same answer as
  before.
  The scan of an answer's map for one location asked (`answerOfCode`, `answerOwn`) reads the map the
  other way once for that location, not once for each entry of the map (`AnswersAt`, research report
  143): asked of each location of an answer that escapes, the scan of an answer of 4 096 locations was
  16 million reads of a map. It gives `locsMeet`'s answer, pair for pair (safe builds check it for
  layouts of at most 64 entries).

  **The duplicate test is about linear in the cells** (`Frame.runsShare`, research report 138). The
  tests of a set of runs for one cell in two of them (§4.4) compared each pair of runs atom by atom: `f
  p = p` over nested pairs of 4 096 lists did 8.4 million pairs for 4 instructions, and a part of a
  construction was compared with every part before it. A set of more than 64 atoms is now tested in one
  pass, run by run, each atom against the runs before it, ending at the first pair that is one cell:
  two atoms can overlap only at one root and entry, so each atom is grouped by them (a lookup); a group
  of at most 32 atoms compares each pair; a larger one keeps, for each path, two atoms at it and two at
  or below it, of two different `via` keys (an atom with no `via`, or one through a root that is not
  linear, has the key 0), and an atom looks up its own path and each path above it to the group's
  shallowest. Two atoms at comparable paths are one cell unless both were read through two apart parts
  of one root (`viaApart`), so one of the two kept is one cell with the atom whenever any atom there is.
  Atoms read through one part (`via`, `via_e`) have their own tables, and a pair found there is tested
  for its `via_path`; when that fails, the atom is compared with each atom of its part. Two atoms of two
  keys can still be two cells, read last through two entries of one later root (`via2Apart`, §4.4, *Two
  readings through a later root*): where the atom found is apart from the atom so, the atom is compared
  with each atom of its group (research report 159), each pair a unit as before. The largest run
  is taken last, and is only looked up. Each atom grouped, each path looked up or added to, is a lookup;
  each pair compared is a unit. A set of at most 64 atoms is tested in pairs as before, and a safe build
  checks there that `runsShare` answers the same, with its groups compared in pairs and with every group
  tested by tables (`checkShare`). A test whose answer is already yes (a `twice` part, a duplicate found
  before) is not run. After `runsShare`, the parts of a location are tested in pairs only where one of
  the two is an answer or a held function's answer (an answer has an alternative, `alternatives`): the
  pairs are enumerated from those parts, in the order of a scan of every pair, so a location of `n`
  parts and `k` answers costs `n·k` and not `n²` (#2776). Before, the scan of every pair skipped the
  others with no unit: a location of one fresh list read through a chain of thirteen helpers of two
  arms each, at 150 call sites, took 22 s of a ReleaseSafe compiler before its limit; it takes 7 s, and
  the units are the same. The walk of a few entries of a construction of many parts reads only the parts
  that hold a location at one of them (`builtIndex`, made once in a frame), so the walk of each entry of
  a record of `n` fields in `finish` costs `n` and not its square. A list literal past the budget makes
  no projection (`listOf`): a list nested 400 deep made one for each level on the way back up, each the
  size of its layout times its depth, long after the budget was passed (4.1 s on the gates' compiler).
  The answers are the ones the tests in pairs gave: every dump of the 2 314 ownership roots is the same,
  but where a group now settles and where a budget moved (research report 138 §3).

  **A layout's locations are climbed once, not once for each entry** (#2986, 2026-12-13). Three
  pieces of work on a layout climbed the location trie from each of its entries: the test of each
  pair of a handle and an entry for the entries in a cell's contents (`Frame.innerOf`, `contentsAt`)
  climbed from the entry to the handle's depth and read the handle's labels from the root; `Loc.cover`
  read each entry's labels to the root for its deep level, and climbed from it to the entry of the
  signature that covers it; and each entry kept a copy of its path (`Loc.Table.reps`). A cell nested `n`
  deep in one expression (`Ref.make (Ref.make (… [ 1 ]))`, or each level in a record, a `Maybe`, a tuple,
  a constructor, a list or a `Dict`) has a layout of up to `n` entries `n` deep for each level, so the
  three took about n⁴ steps and n³ steps and words where the walk counted about n³ units: 800 deep took
  21 s before it passed its budget (40 s with each level in a `Maybe`), and at 1 600 deep the copies
  held 2.1 GB, whose page faults were three quarters of its 2 s. Now each layout's trie is made once for
  the cells (`Frame.cellTree`): each location of an entry and each above it is a lookup, and the walk of
  the trie in order gives each entry its depth in a cycle and the span of the locations below it, so
  that one location is above another where its span holds the other's (one comparison). Its work is
  counted where the test of each pair was, at the first reading of the cells of the layout
  (`innerOf`), and never more than that test counted; a check that counts no work leaves it to the next
  reading. A location's entry into a deep level is made with the
  location (`Loc.Table.loc_deep`). `cover` keeps the answer of each location it climbs from for the
  entries of no deep level below it (`coverAbove`); safe builds compare it with the climb from each entry
  for layouts of at most 64 entries. A layout keeps each entry's path as its last step over the path
  above it (`Loc.Table.Reps`), each step of its visit once, and still counts the path as the copy did.
  No answer changes; work that was counted is counted the same or less, so a module that passed its
  budget before can pass it later or not at all, never sooner. The nested shapes of #2986 at 100 to 1 600
  deep now take at most 0.7 s each (1.05 s for a `Dict` 1 600 deep, ReleaseFast); each is a limit past
  200 to 400 deep, and five that were limits at 100 or 200 deep are judged now.

  **The duplicate test leaves out the pairs that are apart before a look at them** (`Frame.shareWith`,
  `Frame.shareEach`; #2567). In a group that is tested in pairs, an atom cost one unit for each atom of
  its group, also where no pair of them could be one cell. Two sets of such pairs are known with no
  comparison. First: with a selection of runs (`deriveLinear` with a callee's claim tests only a pair
  with an answer of a function parameter, or with an entry that is one of two at one wide entry of
  the callee's result, §3.4), a pair counts only when one of its runs is selected. Where no run is
  selected, the test answers no and counts no unit, not the lookup of each atom either.
  Second: two atoms that were read last through two entries of one root that holds each cell once are
  two cells (`via2Apart`, §4.4, *Two readings through a later root*). A group keeps the atoms of the
  first such root among its atoms (its *part atoms*) apart from its other atoms, with the set of the
  part atoms' entries (256 bits, by the low 8 bits of an entry). An atom of that root whose entry is
  not in the set is compared with the other atoms only: one unit for each of them and one for the
  set, which is at most the group. An atom whose entry is in the set, by its own entry or by another
  with the same low bits, is compared with each atom of the group, as before. The atoms that are
  still compared are compared in the same order, and a group of more than 32 atoms has its tables, as
  before. No pair that is left out is one cell, so each answer is the answer as before, and no test
  counts more units than before: a declaration that was judged is judged, and a limit can become the
  verdict that the checker reaches with more room. One bound gets smaller with the units, so this
  has one exception in principle: a walk holds no more items than its units and 2^20 (*What a walk
  holds grows no faster than the work it counts*, below, #2599). The duplicate test makes no item,
  so the change takes units only from work that holds nothing; a walk whose items were covered only
  by the units of those comparisons would pass that bound now. Over the ownership roots the most a
  walk holds is 0.21 of what it may, and no root's dump changed. A safe build runs the test of each atom against
  each atom of its group again, for the first 16 sets of a module that have more than 64 atoms in
  two runs or more and each 16th after them, and stops where the answer is another or the units are more
  (`checkShareCuts`, §9); a set of at most 64 atoms is tested by every pair of runs, with the pairs
  left out and without, and by tables (`checkShare`). The loop over a chain of states of #2567
  (`loop t k = if k ≤ 0 then t else loop (step t) (k - 1)`, where `step` sends each constructor to
  the next one) tests the answer of each round two times: once with a selection in which no run is
  selected, and once where each run is an entry of the recursive call's result, which holds each cell
  once. At 24 constructors of two lists each, the walks of `loop` need 2.04 million units where they
  needed 2.57 million, and at 40, 7.96 million where they needed 11.78 million. A chain of 26
  constructors of one list each is judged: its walks need 1.39 million units of the 1.66 million that
  `loop` may do, where they needed 1.75 million. With two lists each, the loop is judged at 13 and at
  22 constructors too (before: at each even number from 12 to 20). The rounds of such a loop are still
  as many as its constructors, and each walks the body from nothing (#2567).

  **A question of an own cell's escape reads only the escape atoms at its root and entry** (`Frame.escIndex`,
  #2832). Where a frame publishes its contract (`finish`, `atomSrcsIn`), each own cell it names asks whether
  an escape of the frame holds it (`freshSrc`), and the answer is kept, by the cell's root, path, entry
  and position, for the escape atoms tested. Two atoms are one cell only at one root and entry
  (`overlap`), so the frame indexes its escape atoms by them, a lookup each, once: a question reads a
  lookup and the escape atoms at its own root and entry that it has not tested, a unit each, from the
  latest back. Before, each question read every escape atom the frame had: a walk of a recursive type
  that holds cells names an own cell at each location of its deep level, and lets as many atoms escape
  (what a function that renews the cells stores, `flowStored`), so the reads grew as the square of
  the type. With `Js.Ref` a cell (#969), `Schema.shapeOf` spent 2.35 of the 3.5 million units of each
  round of its group on them and passed its budget (8 726 528) in the third round: `Schema` published no
  contract, and every module that imports it read it as unknown code. Now it is judged in four rounds
  of about 1.3 million. The answer is the scan's, so no verdict moves but through the budget; safe
  builds compare the two where at most 256 escape atoms are new (§9). `run/RecursiveTypeOfCellsWalked`
  (a recursive type that holds core `Ref` cells, walked by a function whose callbacks renew them) passed
  its budget before.

  **The escapes of a write are read by its roots** (*added 2026-12-31*, #3298; `Frame.writeEscaped`).
  A write that a frame demands is refused where an escape of a context on a run with the write's holds
  one of its cells (`demand`). Two atoms are one cell only at one root and entry (`overlap`), so the
  demand reads, for each root and entry of the write (the keys of its index, `WIndex`, or each atom of
  a write of few atoms, a unit each), the escape atoms at that root and entry (`escIndex`, which
  indexes each escape atom once, a lookup), a lookup and a unit for each atom. A frame with no escape
  reads none, and where the scan of every escape, a call for each at most, costs no more than the
  least that the lookups cost, the demand scans them as before. Before, each demand read every escape of the frame, a unit each and a call for each escape
  of a context on a run with the write's: a chain of `n` lines that each write a list and hand it on
  read about n²/2 escapes, 3.0 of the 106.2 million units of the chain of 200 `case`s on a `Result` of
  `test-perf`. The answer is the scan's, so no verdict moves but through the budget; a safe build
  makes the scan again for the first 64 writes of a frame and every 16th after, and compares the two
  (§9).

  **The test that a value's parts are apart is made once** (*added 2026-12-31*, #3298; `apart_memo`).
  Whether no cell is at two places of one value (`valueApart`, the test of each argument of a call and
  of each operand that a write reads) is kept for the frame, by the value and whether a store is tested
  (`store_apart`): a value never changes once it is made, and nor do the runs of its roots' entries or
  whether a root holds each cell once (`linear`). The one fact of the depth it is asked at that the
  test reads is the bound of 8 on the nest of constructions and joins (above): a no answered at one
  depth is the answer at any depth deeper, and a yes is the answer at any depth at which the deepest
  construction or join it read stays inside the bound. It is not kept, nor read, where the write in
  judgement has a context or a set of paths (`armLive` reads them), under `drop_old`, inside a walk of
  values or a check (§9), past the budget, or where the test met a function value or a value of no
  claim (what such a value holds can grow while the walk runs). A kept answer is a lookup. Before, a
  chain of `n` calls, each handed the value the line before made, tested the parts of that value again
  at each later call that reached it: 7.0 of the 103.2 million units of the chain of 200 `case`s on a
  `Result`. A safe build makes the first 64 tests that a kept answer replaces again, and every 16th
  after, and compares them (§9).

  **The runs of new names are walked once** (research report 134). The run of a `version` or `taken`
  entry holds older atoms, and their runs older ones again, so a chain of `n` writes reaches `n`
  entries from its last name. Three walks follow those runs: `markAtom` (the flags of the contract),
  `groundOf` (what a line rests on) and `atomSrcs` (the sources of a contract). Each goes with a work
  list, not by recursion, and counts each entry it opens and each atom of that entry's run. A run
  never changes once its entry is made, and marking is idempotent, so each entry's run is marked once
  for each flag in a walk, and its highest ground is kept (`RunFact`): the `n` writes of a chain cost
  `n` entries over all of their demands, not `n` each. *Before, each of these walks visited every
  entry again for each write, and counted nothing: 400 writes took 17.8 s after the budget was passed.*
  The tests of pairs count the elements they pass over too: each escape and each read that a demand
  skips (another context, an earlier time), each answer it compares, and each context that the test of
  two contexts climbs to their common case (`compatible`): a write and a read in two arms of cases 2 000
  deep cost 2 000 steps for each pair and counted 1 (the review of report 134).

  **A climb of the arms is a few steps** (*added 2026-12-19*, #3036; `Ctx.jump`, `ctxUp`). Each arm's
  context has a jump to a context above it (Myers' skew-binary jump pointers, `jumpOf`, made with the
  arm), so a climb from a context to a depth reads O(log depth) contexts and not its depth, whatever the
  order the arms are made in: the climb of `compatible` and the test of `ctxAround` (is an arm around
  another) take the jumps, and `ctxLca` too. `compatible` counts each context it reads, as before, and
  `ctxAround` a unit for each four, as the climb of a path is (`comparable`). *Before, `meet` asked
  `ctxAround` of each atom of each arm of each join a walk of values met, and the climb was the depth
  between the two arms, counted nothing: the n⁴ meetings of the nested writes below climbed n each, n⁵
  steps of which no unit was counted.* A safe build climbs by the parents too and finds the same (§9).

  **The meetings of an arm's run are counted** (*added 2026-12-20*, #3039; `meetRun`). A join meets
  each atom of each live arm's run with the arm (`meet`), and tests whether the run is in the tree
  below the arm (`segUnder`). Each atom met is a unit, and each meeting looked up or made is a lookup
  (`Loc.lookup_units`); atoms one after the other in one context meet once, since `meet` answers the
  same for the same two contexts. `segUnder` counts each atom it reads. *Before, neither counted
  anything: two chained joins, a `case` 60 wide nested two deep and a second whose every third leaf
  is the first, met about 1.5 million atoms, each a meeting of its own, at about 60 ns each.* A walk
  whose meetings were most of its work now spends its budget on them: six programs of the scale
  generator of #3039 (`if` chains 10 wide nested two deep, six joins in a chain, whose leaves are
  records) that were judged in 0.3 to 0.4 s, with a third of their work uncounted, are a limit of steps
  at the same time.

  **A run met again is looked up** (*added 2026-12-31*, #3474; `meetRun`, `RunMemo`). A chain of
  `case`s one after the other meets the same run with the same arm many times: in the 128-line chain
  of `sequential_cases`, 79% of the atoms that `meetRun` met were in a run that the frame had met
  with the arm before, mostly within the last 31 meetings. So the module keeps the last 32 runs of 16
  to 8 192 atoms that its frames met, each with its frame and arm, what the meetings answered and the
  units they counted. A run met again by the frame with an arm (the same atoms, in the same order) takes the answer kept and
  counts the units kept, so the count is what the walk would have counted, unit for unit, but for
  the meetings that the walk made new the first time, one unit each, which are not new the second
  time and are not counted again. A kept answer is never taken where the units would pass the
  budget: the walk is done then, and counts as before. The kept runs and answers are bytes of the
  walk (*What a walk holds*). A safe build walks again the first 64 runs of a module that are looked
  up and every 16th after, and stops where the answer or the units differ.

  **A run whose repeats were removed is looked up** (*added 2026-12-31*, #3474; `uniqueLarge`,
  `UniqMemo`). In the same chain, 62% of the atoms of the large runs whose repeats `uniqueTail`
  removes were in a run that it had been handed before, and 2 256 of 2 884 such runs had no repeat.
  What stays reads the atoms alone, so the module keeps the last 16 runs of 17 to 8 192 atoms for
  all its frames, with what stayed: a run handed again takes what stayed, and counts what the
  removal counted, by its caller, as before. A safe build compares
  as the memo of meetings does.

  **Work past the budget is not done** (*added 2026-12-20*, #3039; `chargeStop`). Past the budget no
  write of the declaration is judged (§3.3), so what a walk would still find is read by no test. A loop
  over a run that counts its work first (the copy of a kept run, `copyAtoms`, `uniqueTail`, `fewIn`,
  the runs of a join's arms, `meetRun`, the index of a write) does nothing once the count passes the
  budget: a copy leaves a cell of no frame (`outside_atom`) in its place, a run keeps its repeats and
  its readings, and a write is not indexed, so each test of it scans, counts and answers on the
  pessimistic side. A check that counts no work (§9) restores the count and does all of its work, so
  that it compares what a step found. *Before, the count was taken and the work done anyway: the walk of
  six chained joins passed its budget at the first copy of a run of 12 million atoms, then made that run
  unique in a table of 12 million entries, 0.6 GB, and indexed the write of 2.4 million atoms that the
  rest of the walk gathered.*

  **The tables of a run hold its places, and the walk counts them** (*added 2026-12-20*, #3040;
  `Frame.RunSlots`, `Frame.heldScratch`). The module keeps one table for each pass over a run of
  atoms that a step makes and empties again: the names that `uniqueTail` keeps, the groups of readings
  of `fewReadings`, the atoms of `cellAtoms` and of `tagPaths`. A slot of each holds the place of an
  atom in the run (4 bytes), read as that atom where a lookup compares it, and `fewReadings` makes a
  state only for a group of two readings or more, in the order the groups come; each answer is the
  table's of the atoms before. These tables and the lists beside them, and the scratch of the duplicate
  test of a set of runs (`runsShare`), count toward the bytes of the walk at their largest (*What is
  counted*, below). A lookup in them hashes the atom's words (`atomHash`), and so does each other table
  of the checker whose key is whole words (`Loc.FastMap`). At 2²¹ atoms such a lookup takes 14 ns (5 ns at 2¹⁴) in a release
  build, about the 4 units it counts. *A charge that grew with the table (2 units for each doubling
  beyond 2¹⁵ entries) was tried and withdrawn: it turned programs judged in 0.3 to 0.5 s into limits
  (two chained record joins 900 wide; 100 random joins), while the joins of 3 000 arms it was for spend
  their time in meetings and in the faults of their memory, #3042.* *Before, the tables were keyed by
  the 48-byte atoms and hashed by the standard library's Wyhash, `fewReadings` made a state of 108
  bytes for each name, and none of it counted toward the bytes: the inner joins of two chained joins
  140 wide, each a run of 920 000 atoms, made two tables of 111 MB and 100 MB of states outside the
  bound, and the walk reached its limit of steps in 1.07 s at 772 MB. It now reaches its limit of bytes
  in 0.5 s at about 400 MB. In a safe build the Wyhash calls were a fifth of the time of a chain of 5 000
  writes.*

  **A read of a name of a chain reads its run in one step when the run is old** (research report 135).
  A read of the `n`-th name of a chain holds the `n` older names in its run, and each demand of a write
  before it tests that read: a write `k`, then every later read, each of `n` atoms. Every atom of such a
  run is an old name for the write (its `dead` is at or after the write's time), and an old name is no
  holder (`isOld`, §5.1). A run never changes once its entry is made, so its lowest `dead` is found once
  (`RunFact.old`, one scan) and a run whose every atom is old for the write in judgement reaches nothing,
  in one step (`runReaches`); a read of part of a root tests its atoms where they are, with no copy
  (`refReaches`, the atoms that `leavesOwnWalk` and `rootLeaves` make). Safe builds check, for runs of
  at most 64 atoms, that every atom of such a run is old. The answer is the one the scan gives, so no
  verdict moves but through the budget. The counted work of a chain is still quadratic in its length
  (each pair of a write and a later read is a step), and a chain of more than about 800 writes in one
  function reaches the declaration's budget (about 550 before research report 145 indexed the write,
  below). *Before, the pairs were counted by the old names they passed over, so about 85 writes reached
  the module's budget.*

  **A part of a join is projected once in a frame** (`proj_memo`, research report 135). The arms of a
  join can be values of earlier `case`s, so the values of a walk are a DAG, and `project` made the part
  of each arm again for each path that reached it: a chain of `n` `case`s each of which can answer the
  value of the one before (`t1 = case t0 of Node _ (Just t) → t; _ → t0`) made 2ⁿ joins, each counted
  as its arms while its allocations went uncounted (about 0.1 µs a unit; 20 levels to a limit in 0.7
  s, 400 levels in 3.6 s). A value never changes once it is made, so its part at one step is the part a
  second projection makes: it is kept, by the value and the step, for the rest of the frame. A chain of
  `n` `case`s now makes at most a part for each of its values and each step, O(n²) for `n` levels.

  **A join of a cell's versions is read once at each path, and a value read now is no deeper than
  before** (#2599). After each `case` whose arms renew a cell, the cell's latest version is the join of
  the arms' latest (§13 item 6), and an arm's latest can be the join of a `case` inside it. Each reading
  of the cell reads its latest at a path (`reroot`), and two things made the joins grow faster than the
  work they counted:
  - `reroot` made the whole join again at each reading, and counted nothing. It is now kept, by the
    join and the path, for the rest of the frame (`reroot_memo`); the lookup is a lookup, and a join
    made is a call and its arms.
  - A value read now (`cellsNow`) whose every arm read as one value was a join of copies of that value.
    The arms of a join of versions all read as the cell's latest, which is that join itself, so each
    second reading (`apply` reads its arguments again after `cellsApart`) made a join one level deeper,
    and the next reading of it made each copy again. Such a join is now the one value (§13 item 6).

  One function that makes its own cell and nests an `if` `d` deep, each arm writing the cell, has `2ᵈ`
  ways through it. Before, depth 6 (300 lines) made 262 143 joins in `reroot` and 533 360 values in
  all, and passed its declaration's budget at 0.9 GB; depth 8 made 33.7 million values before it
  passed its budget, and held 4.4 GB; depth 9 ran out of memory past 9 GB, before any limit.
  Now depth 9 makes 7 154 values and 8 180 arms and parts, and is judged in 0.5 s at 61 MB
  (ReleaseSafe, self-hosted); the shape family of `bench/ownership-sweeps/nested-arms.mjs` (depths 1 to
  10, `if` and `case`, a cell made or handed, arms that write or read, the nesting in a local
  function or not, a loan before it or in each arm) ends in a verdict or a limit in at most 1 s and
  110 MB each. The limits it meets are the pairs of a write and a later read (above), which are
  counted: depth 10 has 2 046 writes, each paired with the reads after it.

  **What a walk holds has a bound of its own** (`Frame.heldBytes`, `Frame.heldTest`; #2599, #2847). The
  walk of one declaration holds at most **2²⁸ bytes** (`Check.held_limit`, 256 MB): one number for
  each walk, whatever the declaration earns. It is not the units that the walk has counted and not
  its budget, so a change of what a step counts changes no test of this bound, and the budget of
  work does not read the bytes. Past it the declaration is past its budget, and its limit line says
  so ("the walk holds more than 268435456 bytes …"). The line names no measured number: that number
  is the count at the test that found it.

  *What is counted.* Each element of each store that a frame keeps (`quiet_parts`: values, the arms
  and parts of joins and constructions, roots, their entries and their run facts, kept atoms, reads,
  escapes, demands, contexts, memo entries), of the frame, of the frames it is in and of the frames
  of the walk that ended, **at a fixed size for each store** (`Frame.held_sizes`: the bytes of one
  element in a 64-bit release build, written out). And the frame's list of atoms (48 bytes an atom),
  at the largest length that it had at a moment when the frame made something that is counted: that
  list holds the runs of the entries of roots and the atoms of demands, and the atoms of a step
  while the step runs. *Amended 2026-12-20 (#3039):* a copy of a kept run into a list of atoms (the
  memo of a walk of values, of the frame's joins, of a whole value, and the run of a root's entry,
  `copyAtoms`) is such a moment (`heldCopy`): the walk of six chained joins grew its list of atoms to
  three times the length it counted, by copies alone. The list of what the readers of a frame hold counts the same way: a walk of
  values appends to it and removes its own repeats at its end. A store that a step empties again
  (the memo of one walk of values and its two buffers, the memo of flows and its arguments, the
  list scratch, the roots of cells, the values that the later reads of one write found to reach
  none of its atoms, and the marks of shared handles that an arm takes off where the next arm
  starts, with their log) counts at its largest length, because its memory stays. And
  the two columns of the instructions that a frame makes where it asks for the parents of its
  body's instructions (`ensureParents`; #2769, #2843) count 4 bytes an element: they are as long
  as the declaration's instructions for each frame that asks. The atoms that the answer of a
  function parameter was handed (`Answer.base`) are in a list behind the answer, and the sources
  and the given atoms of each slot of a function's draft (`FnDraft.supply`, `FnDraft.given`; 8 and
  52 bytes) are in lists behind the draft: the frame counts them by itself. The events of the
  frame's own moments and the writes that its plays note for them (`events`, `ev_vals`,
  `play_writes`, `play_after`, `parks_own`, `ans_held`; §13 item 11) are stores of `quiet_parts`.
  *Amended 2026-12-17 (the merge of #3005 into #2847):* the atoms that switch points kept of what
  the body stored (`parked_atoms`, `park_atoms`) went with #3005, and the frame no longer counts
  them by itself. It counts each tree of the cells of a layout
  that a frame keeps (`cellTree`: the tree, 80 bytes, and 10 bytes for each entry of the layout),
  once, at its first use by a step that counts work; a tree is behind an element of `cell_inner`,
  which counts its pointer only. *Amended 2026-12-20 (#3040):* the module's tables and lists of one
  run (*The tables of a run hold its places*, above) count at their largest in the walk: a table at the
  slots that the standard library gives a table made for the run's atoms (`Frame.tableSlots`), times a
  written-out size of a slot (`Frame.scratch_slot`), and the lists beside it at their lengths
  (`scratch_each`); the duplicate test's scratch by the lengths of its lists and tables
  (`ShareScratch.bytes`). A list or table far larger than the run it is made for is let go. And the stores of one call's kept reads (`other_memo`,
  `other_buf`, and the lists of `apart` but for the two of the write in judgement), which the call
  empties at its end, count at their largest bytes (`heldCall`), as the stores that a step empties
  again do. *Amended 2026-12-31 (#3474):* the argument atoms that a call keeps for its result
  (`paired_memo`, `paired_buf`, *The result is read once for each of its locations*, below) are
  emptied where the outermost call that keeps them ends, and count at their largest, as those
  stores do: kept for the whole walk, they were 61 MB of the 208 MB that the 200-line chain of
  `sequential_cases` held. The memos of meetings and of removed repeats are the module's, as its
  tables are: each slot counts at the largest run that it kept in the walk, 64 bytes an atom met
  (the atom and its arms) and 52 an atom of a removal's run or of what stayed (`memoHeld`).
  Kept by each frame, and counted at their capacities, they made a walk of many lambdas hold more. The sizes are written
  out, and are not what the build of the compiler gives: a pointer is 4 bytes in the playground's
  build, and a safe build adds a tag to two of the element types, so the count would differ between
  two builds of one compiler, and a safe build reaches a release build's limits (§9).

  *When it is tested.* The count never gets smaller in a walk, and it is tested when the walk of
  the declaration ends. So whether a walk is a limit does not depend on the moments of the other
  tests; they only stop a walk near the bound and not at its end. The bytes are counted where they
  are made, in a counter of their own (`Mod.held_new`, `Frame.heldNew`): a value with its arms or
  parts (a value of no arm and no part at each 4 096 of them), a root with its entries, the run
  facts, the two columns, the atoms of an escape, of a kept read, of the run of a root's entry, of
  a demand, of what an answer was handed, of a write that a play notes for the frame's own moments
  (`play_after`), and of the second copy that the memo of joins keeps, a tree of the cells of a layout, and the empty
  slots that a frame adds to its lists of trees and of indexes of slots. A source that made no
  byte counts nothing: the run of an entry of a new root is empty, and the count for each entry of
  each of 1 000 wide roots cost 6.8 % of that walk. At each 2¹⁶ of them for each frame of the chain
  (`held_every`), the test reads each store of each frame of the chain. A safe build also checks
  that no store of a frame counts fewer elements than at the test before (§9).

  *What it is not.* It is not the memory of the process. The frames of a walk allocate in the
  walk's arena, which frees nothing before the walk ends: each time a list grows, its old buffer
  stays (#2855). *Amended 2026-12-20 (#3039):* a block of 64 KiB or more is a block of its own
  (`Check.WalkArena`), freed or moved where its list grows, so the old buffer of a large list does
  not stay; the old buffers of the small lists do. The walk of two chained joins 60 wide held 1.1 GB
  where it now holds 390 MB, and 920 MB with the arena alone. The arena also kept a slice of a list
  held across an append to it readable, and a walk may keep such slices (`finishDemands` holds the
  write's atoms, a slice of the list of atoms, across its tests): so a safe build gives no large
  block back before the walk ends, fills each one freed or moved with a poison, and checks that the
  tests that hold a write's atoms find the list of atoms where it was (§9). *Amended 2026-12-20
  (#3040):* on Linux a safe build gives the whole pages of such a block back to the system and closes
  them to reads and writes instead (`WalkArena.retire`), and poisons only the bytes around them: a read
  through a stale slice stops the program where it reads, and the block holds no memory. Each such
  block splits a mapping of the process, so at most 8 192 of a walk are closed, and the later ones are
  poisoned. A chain of
  5 000 writes held 1.09 GB in a safe build, and 0.46 GB now, against 0.27 GB in a release build.
  *Amended 2026-12-31 (#3417):* in a release build the large blocks live where a walk ends, and each
  one freed, go to a pool of the module's walks, at most 64 MiB, and a large block asked for later
  takes one of at least its size and at most twice it (`WalkArena.pool`). A block the system maps is
  new pages, and the 72 chains of report 135 touched 0.94 GB of them for the first time, a third of
  their time. A safe build keeps no pool: it retires each block a walk lets go and gives the rest
  back at the walk's end, as before. The other lists behind an element (the indexes of a pair of layouts and of a
  construction's parts) are not counted: each is filled by work that the budget of units counts,
  so that budget bounds them, and not this one. Nor are the other stores of a frame that are in no
  store of `quiet_parts`. Each is a fact of one step, or a list that one step fills and empties,
  and the units of that step count the work that fills it. For example: the runs that a call
  judges again at its end, the last runs of readers and the constructors of a call's arms
  (`parked_runs`, `reader_runs`, `ctor_facts`); the atoms of one read (`scratch`); the index of
  the write in judgement (`w_ix`, `apart.hits`, `apart.pass`); the state of one call's plays of
  its callee's moments (`Play`, and the write sets of `playParks`). Nor is a contract, the
  moments of its handles (`Contract.moments`) among them: §13 item 11 (B) bounds a contract's
  moments by its locations and kinds, with no count of events, arms or rounds.
  And a
  loop that makes other items than the ones above (a read, a memo entry) with nothing
  counted between them is bounded by its own count of units and by the test at the end of the
  walk.

  *History.* Before #2847 the bound was the units counted so far and `decl_floor`, with the reason
  "an item is at least a unit". That is not so: a root has an entry for each location of its type,
  and its run facts as many, with no unit for either. Each change that lowered the units of a walk
  took room from it, and each change that removed a call moved the test, which ran at each 512th
  call. The first form of #2847 bounded the count of items by the declaration's budget and
  `decl_floor`: a walk of little work and many wide roots then held 34 million items in 1.8 GB.
  The owner's decision of 2026-12-09: the bytes, and one fixed limit.

  *The units of what grows.* Each builder of a structure that grows with arms, joins, runs or
  renewals counts what it makes:
  - `joinCells`: each root and arm it joins, and each root it looks up among the keys;
  - `joinVal`: its callers count the arms (a `case`'s arms are evaluated, `projectJoin` is a call and
    its arms, `joinCells` above, the returns of `finish`);
  - *Withdrawn 2026-12-30 (#3341), with §13 items 4 to 12 (§13 item 14, *What goes*): the next five
    entries, `saveCells` to `runWriter`, and `joinCells` in the entry above.*
  - `saveCells`: each tracked root it saves, at each `case` and each operand that may not run;
  - `reroot` and `cellsNowIn`: each join and construction they visit or make;
  - `versionOf` and `renewHandle`: each entry of a version is a walk of values (`leavesAs`), and each
    renewal's sources a call (`expandSrcs`);
  - `noteReturnCells` and `backfillCapture`: each entry of each tracked root's contents noted at each
    return point;
  - `runWriter` (§13 item 12): each other operand and capture it judges a writer's run against, at each
    switch point; the reads, demands and renewals of the run count as they do anywhere.

  **A wide record costs its width, not its square** (research report 145). A literal of 3 000 fields
  and one update that writes all of them took 7.9 s of the checker (ReleaseSafe), with no limit, and the time
  grew with the square of the width. Five loops each cost the width once for each field, and each is
  a lookup now, with the same answers:
  - **The budget reads the layout that the walk makes** (`Mod.budgetPlace`). A reference to a local
    earns for the local's layout: the walk's value of a reference is the local's (`.local` in
    `evalInner`). Its own type is an instance of the local's that the type check copied for this
    reference alone, and the adapter read each copy whole, uncounted: n references to a record of n
    number fields were n² reads of a variable, almost all of the 7.9 s. The adapter's work is
    counted now (`Groups.Adapter.var_work`, `Check.var_units`, a lookup each: `Mod.chargePlaces`),
    a field whose type is a leaf is read with no stack (`childId`), and the budgets stop being made
    once the location table's work passes `module_cap`: the module passes its budget whatever the
    rest earns, so no more of it is done. A reference to a top-level value still reads its instance,
    which the walk projects (`.top`): counted, so the cap bounds it (a top-level record of 3 000 fields
    read field by field reaches about 78 million units, 0.8 s of ReleaseFast).
  - **A write of more than 32 atoms is indexed** (`Frame.indexWrite`, `w_index_min`). The tests of
    §5 compare the atoms of each other operand, escape, answer and later read with the write's; two
    atoms overlap only at one root and entry, so the write's atoms are grouped by them (and by root, for
    `rootReach`), and an atom compares its group only (`atomsReachIndexed`, `overlapIndexed`). An atom
    looked up costs a lookup and its group, and never more than the scan of the write it replaces.
    The write of every slot of a record of n fields, against the n later reads of its fields, was
    n² pairs of atoms; so was a chain of writes, whose
    write names every older name (§5.1). The groups are runs of the atoms in the order of root and
    entry, each in the order its atoms came. *Amended 2026-12-19 (#3039):* **the index is made by
    a count of the atoms of each root and entry and a placement of each atom at its group's run**
    (`Frame.placeByKey`), where a test first reads it (`makeIndex`; a write that no test compares
    is not indexed): two lookups an atom, and a sort of the keys, of which there are no more
    than the atoms and most often far fewer. It is counted so, at each write it indexes: a step an
    atom for each pass, a lookup and a step for each key, and the keys times their logarithm where
    they came out of order (they most often come in order, by root, and need no sort). It gives the list that a sort which keeps the
    order of equal atoms gives. Before, that sort made it, after the turns of the runs in reverse
    (`orderByKey`, `turn_min`; #2711), and the index was "not counted apart (it is linear in the
    write's atoms)": a sort is not linear, and a write of a join of wide joins, about 850 000
    atoms (a `case` 40 wide nested two deep, then a second whose every third leaf is the first),
    spent seven tenths of its walk in the sort of its 48-byte atoms, which counted nothing: 1.7 s
    to the limit of its steps. A safe build checks the order of each list, and a unit test compares
    `placeByKey` with the sort alone.
  - **A projection of a construction of more than 16 parts is a lookup** (`Frame.builtPart`): its
    parts are indexed by step once in the frame, the first at each step, as the scan finds. The first
    projection scans, as before (most constructions are projected once); the second costs the scan and
    makes the index; each later one is a lookup. A field
    read of each field of a record of n fields scanned its n parts.
  - **`rootReach` reads only the entries of a root that hold a run** (`Frame.runEntries`, for a root of
    more than 32 entries, made once its entries are, which never change after; the first list costs the
    scan of every entry, and safe builds check it for roots of at most 256 entries). A
    record literal's root has an entry for each field value, none with a run, and every operand of an
    update that is a field of it scanned them all.
  - **A projection's inverse is sparse where the child is small** (`Loc.Proj.down_keys`): where the
    child's entries are at fewer than an eighth of the parent's, it names the entries of the parent
    that they are at, not every entry of the parent; else it is dense, as before (an element of a list
    is most of its layout, and a search for each entry cost a quarter more on research report 138's
    lists of references). The projection of each field of a
    record of n fields made an array of n, so n² in the location table (the module's work): a record of
    1 000 lists at 30 types reached the module's budget there (research report 138 §9).
  - The copy of an update looks up each field it names in a sorted list (`recordUpdate`), not in the
    list of every field named.

  No test costs more units than the one it replaces, so no budget moves toward a limit (the review of
  research report 145 found a declaration at its cap that gave up earlier when an index was charged up
  front).

  **The result is read once for each of its locations, and costs what it reads** (research report 159,
  #2532). `finish` reads the frame's result at each location of its layout in turn (`leavesAs`), and a
  call expands the callee's sources at each location of the caller's reading (`expandSrcs`). Five loops
  cost a whole layout, or a whole value, at each location, so a result of many locations cost the square
  of them: `Gpu.Make.checkedIn`'s `Result Error.Error V` has 711, each holding every location of its
  parameters (the answer of unknown code, §3.2), and the module passed its budget there.
  - **A value of no claim, or a closure, is walked once after the walk** (`Frame.finished`,
    `whole_at`): its atoms are the same at every location (`leaves` reads it whole), a value never
    changes once it is made, and every capture is bound when the walk is over. The first walk keeps
    them, and each later read copies them, one unit for each atom, as a hit of the walk of values does.
  - **A reading of a few locations through a map looks them up** (`leavesSet`, `ownAnswer`): the map
    read the other way is made once for each pair of layouts in a frame (`coverHits`, which costs the
    map), and each location asked costs the entries it finds, not a scan of the map.
  - **An argument's atoms at an entry of its parameter are read once for a call's result**
    (`argLeavesKept`, `paired_gen`): with no suffix (§3.4's wide pairs excepted) they are the same at
    each location of the reading that the source is at; they are kept for that call, with the duplicate
    and `hit_all` the read found, and a second read copies them.
  - **Whether a layout holds a record's object is looked up** (`slotHeld`): the slots of each layout
    are indexed once in a frame (`SlotIndex`), and a question costs the depth of its label path, not a
    scan of the layout; safe builds compare the answer with the scan's for layouts of at most 256 entries.

  The answers are the ones the scans gave; the units are fewer. `checkedIn` does 1.1 million units of its
  2.5 million, `checked` 0.84 of its 1.4, and `Gpu.Make` is judged: its two writes are accepted. Behind
  it, `Gpu.Batch.inBatch`, `Gpu.Device.made`, `Gpu.Shader.compile` and `tests/platforms/gpu`'s `readAt`
  pass theirs too; four declarations of `Gpu.Device` and `Gpu.Diagnostics` now reach theirs, since the
  modules before them are walked, and their contracts read, where they were not (no verdict of any
  ownership root moves but the three it gains). A contract that says "these sources at every location"
  once, which a caller would expand once, is not built.

  **An expansion that reads nothing of its location is made once for a call's result** (#2539). A call
  expands the sources of the callee's result at each location of the caller's reading (`expandSrcs`).
  Two things of that location go into an expansion: the labels below the callee's entry (the suffix,
  which the body of a known function reads to find the same part of its answer, `answerOfCode`), and
  the location itself (which the pairing of an argument reads, `pairedLeaves`). An expansion that
  reads neither (`SrcState.entry_read`) is the same at each location that the same entry of the
  callee covers: the frame's own function parameter answers every location of its answer that the
  callee's entry holds (`ownAnswer`), a lost answer holds each argument (§3.2), and a fresh cell and
  `outside` are one atom each. An expansion that walks to a function held in a value (`answerOfHeld`,
  `heldLost`; `SrcState.held_walk`) is not kept either: the walk makes a value at each step and an
  index of a construction's parts, so the check of a safe build cannot repeat it with no effect, and
  each of its locations keeps its own run. `applyAt` keeps the run of the last location that it
  expanded, where the expansion read nothing of it and walked to no held function, with what the
  expansion found (`twice`, `handed`, whether the run
  holds a cell that is twice in the arguments). The next location takes that run where the same entry
  of the callee covers it, for one unit: the two entries of the result name one range of the frame's
  atoms, and a run never changes once its entry is made. A location that comes after a location of
  another entry is expanded as before; one kept run, and not one for each entry, costs a call no
  allocation. What is the location's own (`single`, and so `twice`) is computed for each
  location as before. Only the run of an `alias` entry is kept: a written location has a name of its
  own. A walk past its budget keeps no run.

  The shape: a callee that is generic in its answer and answers what a function parameter answers
  (`through f x = f x`), called with the frame's own function parameter. The one wide location of the
  callee's result holds the answer, and the caller reads it at each of the N locations of its own
  type. Each of them built the same run of N atoms and removed its repeats (none): N² atoms for a
  call. `Gpu.Engine.checkedAwaitIn` has two such calls (`classified classify True value`, with the
  712 locations of its `Result`): 505 524 atoms each, 6.1 of the 14.9 million units that its walk
  needed, of which it earns 10.5 million.

  The readers of such a result are not changed: a reader that takes the result location by location
  (`rootLeaves`, `escapeOnly`) reads N atoms at each of N locations. A contract that pairs the answer
  of a function parameter with the caller's location, as the answer of a known function is paired,
  would make that N; it is a rule of §3.4 and not a limit of this section.

  *Amended 2026-12-30 (#3361): a run that read labels that were not there, and the run of a written
  location, are kept too.* `answerOfCode` reads the caller's location only through the suffix. Where
  the suffix is empty, the question is the same at each location of the caller with no labels below
  the callee's entry: the location is below no such entry, or it is the entry itself. So such a read
  sets `SrcState.suffix_read`, and a read of labels that are there sets `entry_read` as before. A
  location takes a run that read an empty suffix only where its own suffix is empty too
  (`Frame.noLabelsBelow`). A `version` run is kept as well, and a location that takes it is a
  `version` entry. Its atoms are its old names, and those are the same for each location of the
  entry. The rule that a written location has a name of its own is no longer needed, because each
  location has its own entry in the result, which is the written location's own atom. The memo of
  `heldLost` keeps `suffix_read` as it keeps `entry_read`.

  **A callee's result entries with the same sources are asked once** (added 2026-12-30, #3361).
  `answerOfCode` reads the result entries of a known function at one entry of the holder's answer,
  and each entry asks its sources (`answerSrcs`). Where the entry's location is no part of the
  question (`answerPart` is `none`), what its sources add depends on the entry only in three
  places: a `fresh` or `decoded` source read at a held level (`freshOwn`), a wide parameter source
  answered as it is at the entry's own location (`as_is`), and a source that is the answer of a
  function, or held, whose question can be new at each entry and whose escape reads what the entry
  added. `Frame.sameQuestion` tells that the entry has none of those. The first such entry with a
  list of sources is asked; its sources must meet no question, new or asked already (neither
  `SrcState.nseen` nor `SrcState.nold` grows), so that what they add reads nothing of the questions in
  work. A question met again adds `beside` once it is done, and the entry's own question is done
  after it, so a later entry whose sources met it would add what the first did not. A later entry whose list
  of sources is the same, source for source, takes those atoms as they are, for one unit: they are in
  the run already, and a run is a set (`uniqueThin`). The lists are compared only where a hash of
  their fields is the same (`srcsHash`). The question of the later entry is still visited and
  marked done, so its key is in `SrcState` as before.

  The shape: a known function whose answer's deep level holds every location of a recursive type
  below it, through a type variable of a signature (`List.map xs copyNode`, §4.1). Each of the D
  locations of the level is `Loc.all` in the call map and holds the same D parameter sources, and
  each of those resolves to D atoms: D³ at each location of the caller. `run/RecursiveTypeOfCellsCopied`
  is a deep copy of a type of 12 constructors whose `Cell` holds two `Ref` cells.

  **What a holder hands at a renewal is resolved once** (added 2026-12-30, #3361). *Withdrawn
  2026-12-30 (#3341), with §13 item 9: no call renews a cell, so `flowRenews`, `Frame.resolveOnce`
  and its check are gone (§13 item 14, *What goes*).* `flowRenews`
  reads each source of what a known function stores in a cell of a parameter, at each cell of that
  parameter, and for each one it resolves what the holder hands at the source (`flowStored`'s
  `EscSink`), and then at each handle what the holder hands there (`ShareSink`). A recursive type
  has many cells, and each holds the same sources: the same `resolve` was made once for each cell.
  An escape or a share is of a set of atoms at one point of the frame, and a second escape or share
  of the same set adds nothing. So one walk of renewals resolves each source once for each sink
  (`Frame.resolveOnce`), keyed by every field of the source, the sink and `resolve_exact`, which
  are what `resolve` reads of the question besides its use, no suffix and no `deep`. A source met
  again is one unit. The key is exact, and the map belongs to the one call of `flowRenews`.

  Measured on `run/RecursiveTypeOfCellsCopied` with a build that has no budget: `copyNode`'s walks
  needed 26.5 million units on `master` against a budget of 5.3 million, and need 2.0 million with
  the three rules. The issue's program, `run/RecursiveTypeOfCellsWalked` with `copyNode` added,
  needed 118.9 million and needs 4.0 million of 5.5 million. No rule alone was enough there: the
  result entries asked once took it to 11.9 million, the shared runs alone to 10.8 million, and the
  two together to 5.42 million, 99% of its budget.

  **Whether a cell the frame made escaped is asked once for each cell** (`freshSrc`, research report 146).
  Each atom of a frame's result that names a cell the frame made asks whether an escape holds it, and
  the test compared the atom with every atom of every escape. A result whose every location holds the
  same cells (a value read through a wide entry, §3.4) asked it once for each location: in `Schema`'s
  `shapeOf` it was 95 % of the work, 16 million units, and passed the declaration's budget. Escapes only
  grow, so the answer for the escapes tested stands: it is kept for each cell (its root, path and
  entry, and its position in a match of a list pattern, which the test reads too: two positions of one
  match are two cells, §4.4), and a later question tests only the escapes made since, at the cost of a
  lookup and never more than the scan it replaces. The answers are the same. *Amended 2026-12-06 (#2771):
  keyed without the position, the question of one part of a match moved past an escape of the other,
  which holds none of it, and a later question of that other part never tested it: `pick` answered
  `( b, a )` of `[ a, b ]` with `a` handed to a detached fiber, and a push of `a` in place showed in the
  fiber (`run/FreshEscapePositionLive`; its dead twin `run/FreshEscapePosition`).*

  The record shapes of research report 145 now cost about their width: the literal and its update,
  a chain of updates, a record of lists whose fields are moved, nested records, a record passed
  through calls and an entry's model, at sizes 250 to 3 000. Two stay quadratic in the number of
  writes and are counted, so the budget stops them: `n` writes each read by later reads (a record of
  `n` lists, each pushed; a record of `n` records, each written by a helper) are `n²` pairs of a
  write and a later read, and a record of 500 lists each pushed reaches its declaration's budget, in
  0.05 s of ReleaseFast. Every dump of the 2 751 ownership roots is the same. (Since #2535 a write
  passes only the kept reads that it marked, above: the record of lists, each pushed in one update,
  is judged up to 500 fields and reaches the budget at 520.)


  Past either budget every walk returns at once, the rounds of local functions stop (`solveCodes`), each test of
  atoms answers on the pessimistic side (the two can
  share a cell, one cell is at two places, a root is not linear), a walk of runs stops where it is,
  `finish` is not run (no line, no contract: `walkDecl`, `walkSchema`, `walkExports`, `solveCodes`), a
  derived row is read as code that writes and keeps (`rowInfo`), the declaration gives up (§3.3), and
  the module's report has an `ownership_limit` line that names the budget it passed: a loud refusal. A member of a
  recursive group past it stops the group's rounds, and no member publishes a contract. In the entry, a
  budget passed takes every model location out of `own`, so every write the entry judges is refused. No
  other declaration of the module is walked after one passes its budget (`Mod.module_over`), the
  module publishes no contract of a walk, not even of the declarations walked before that one (so what
  an importer reads of it, and what its dump prints, does not depend on the order of its declarations;
  the reviews of research report 135), an importer reads each of its walked declarations as unknown
  code (a worded declaration's contract is its words, which no walk made, and stays), and the module
  authorises no write. Nor are
  the module's derived rows read for its published facts; an importer reads a row with no fact as code
  that writes and keeps. The reads of those rows count against the module's budget too, and a module
  that passes it only there has its limit line as well. The
  `via`s of a schema and the exports of a `--library` build (§6.14) are walked under the budget of their
  declaration. Over the 2 314 ownership roots (research report 138 §4), the declarations closest to their
  own budgets are `Ui.Html.map` (0.59), `bench/corpus`'s `NotesApp.viewSidebar` (0.56) and core's
  `Dict.descend` (0.52); the largest does 2.1 million units (`Main.changeRouteTo` of the Conduit
  example, 0.35). One corpus program of paths more than a hundred levels deep passes its module's budget,
  as before, `DeepPathThroughList` (report 130 §8): its location table's work, about 450 units for each
  layout entry, quadratic in the depth of its paths. `DeepWrittenPath` does 0.59 of its module's.


  *Research report 170 §5: the budget was the walk's, not the declaration's. A recursive group walked
  each member up to 64 times with a new count each time (6.5 s for a 400-line program, about 30 s for a
  member near both limits), and the entry's largest solution took one round for each model location,
  each round over every pair of locations, with no step counted (18.7 s for 800 list fields). The entry
  now reads each fact once and takes away along a worklist (`entryCall`): about the number of pairs of
  locations that meet, not their fourth power. Report 129's review found that a step's own cost grew
  with the layout: one declaration of a record of 2 040 lists took 6 s under the step limit, and
  declarations added up. The loops inside a step are counted now, and three were made to cost their
  answer and not their layout (a record update reads its base's parts, `argEntries` reads an index of
  the call map, `deriveLinear` pairs only entries that hold an atom, and with the callee's claim only
  pairs with an answer of a function parameter).*

**The complexity argument.** A memo-kept judgment costs one unit for each equal use, so a DAG of `n`
closures with `e` captures costs O(e) judgments and O(n) value walks per root walk. Every other loop of a
declaration's walks — the rounds of its groups, the pairs of the demands, the entry's fixed point, the
tests of runs of atoms and the walks of the parts of a value — is counted by the elements it visits, so
a declaration does at most `max_walk_steps` units however many times it is walked. The location
table's work is counted with it. So **a declaration of `n` instructions that walks layouts of `L`
entries in all does at most min(2²⁰ + 32 768·n + 128·L + 2·p, 2²⁷) units**, where `p` is the pairs of
lists in its literals, **a module at most the sum over its declarations and its types, and never more
than 2²⁷, and a build at most the sum over its modules**: linear in the size of the program and of the
layouts its instructions walk, and at most 2²⁷ for any one module, whatever the shape of its types or the
number of its declarations, and the same at any `--jobs` (a module's budget and its count depend on its own source
and the contracts of its imports only). **What a walk holds has a bound of its own** (#2599, #2847): at
most 2²⁸ bytes of kept values, roots and atoms for the walk of one declaration, whatever it earns.
**A unit tracks time** (research report 135): over the 101
programs of 307 measured (the shapes of research reports 130, 131, 134 and 135, the corpus programs
nearest their budgets, and every fault folder of the sweeps) that do more than 5 million units, a unit
took 4.9 ns at the median and 8.3 ns at the 90th percentile (ReleaseSafe, LLVM), and at most 12 ns where
the checker's own walks take the time (a chain of 5 000 writes, whose runs of atoms are made unique in a hash
set). Two shapes take longer for each unit, and in both the time is that of the code that came from v2, which the checker calls and does
not count (below), and the type check of the same module takes 15 to 30 times as long as the checker: a
function of 8 000 calls over a record of 2 040 lists (18 ns a unit, the adapter), and 6 000 `==` sites over records in a module with a `pub eq` (62 ns, the pre-pass). So
a declaration reaches its budget in about 0.4 s, and a module in at most about 1.6 s of the checker's own
walks (2²⁷ units at 12 ns; the time of the code from v2 in the two shapes above is not in units, and no
budget bounds it); the slowest measured, 1 000 functions over nested pairs of 4 096 lists, takes 0.8 s. **The
module's cap** (research report 135 §8): when a module earned 16 384 units for each token, a module of
360 lines that held a literal list of 15 000 numbers earned 500 million units, and 60 functions `f p = p` over those pairs
spent them in 3.2 s. The cap is about 15 times the most that a module of an ownership root does. The slowest program that report 130 found takes 5.2 s for 7 767 lines (40 modules
over one record of 2 040 lists), and the largest ratio of the checker's time to the type check's there was 131 (nested pairs of
2 048 lists, which the type check reads as 11 aliases). The work outside the count is kept, so no round repeats it, and each
piece of it is linear in counted work: a lookup
in a table (`Loc.proj`, kept for each place and step), and the module's published contracts
(`Contract.publish`: the labels of each entry of each layout they name, once for each module, about
four times the counted copy of those labels where the layout was built or read, and a copy of each
contract that `finish` built).

**The code that came from v2** (`src/own2/` until 2026-12-22, now in `src/own/`), which the checker calls, is linear too (research report 131), and its answers are the ones
it gave before:

- **The pre-pass** (`Prepass.run`) orders the declarations by their edges, and the third leg of
  `check/Edges.zig` is every derived row below a declaration's sites. `own/TopEdges.zig` finds the
  same `top` edges in the same order, each target at its first place (a repeated edge does nothing in
  Tarjan), from the sequence of each term, made once: a term on no cycle merges its arguments' and its
  row's, and a term on a cycle of rows walks its group, splicing in what lies outside. The cost is
  the table and the edges it yields, except a group of rows on a cycle that reaches two or more of the
  module's declarations, which is walked once for each of its members that a sequence asks for. Safe
  builds compare each declaration's edges with `Edges.declEdges`' for a table of at most 4 096 terms.
- **The adapter** (`Groups.Adapter.ofTerm`) keeps the instructions of a term it reads in a sparse map,
  not a column as long as the module's instructions, and keeps each reading of an alias under one list
  of arguments (`applied`). A kept reading answers again where a second would do nothing more; one that
  met a family head hands the head's arguments to `contexts` again, each at its last place (an earlier
  copy is never read off that stack). For v2, a reading that reserved a record's row was read again,
  since v2's account counted it; the checker's account has no allowance, so it keeps those too.
- **The family table** (`Family.Table.scan`) keeps the same sparse map and each reading of an alias
  under one list of arguments, with the edges it added, each once.

So a diamond of aliases 64 deep is read in its depth, not in 4⁶⁴ (#2121), and a chain of 3 000
nominal types that each hold 32 others in 0.05 s, not 20 s. The type check's own cycle pass
(`check/Cycles.zig`) still walks the rows below each declaration's sites when the module has a
constant: it is the type check's cost, not the checker's, and research report 131 measures it.
The adapter's reading of a type that adds no place was not counted (`Mod.chargePlaces` counted what it
added) until research report 145; each variable it closes and each field of a record it
reads counts now (`var_units`). In a function of 8 000 calls over a record of 2 040 lists, most of the checker's 0.43 s is the adapter
(`ofVar`, and the freeing of its tables), and the type check of the module takes 11.5 s: the adapter
reads the types that the type check made (research report 135 §3).

The other limits fall to the pessimistic side, so they cost precision and never soundness: a `resolve`
deeper than 12 or an `answerOfCode` deeper than 8 is a lost answer (`lostAnswer`: `outside` and every
argument in sight), and so is an answer whose query has more than 24 answers in work (`SrcState.seen`);
each location of an answer that a holder lets escape is a query of its own (`escapeAnswer`: one query
for all of them filled the 24 with the answers of a wide message type, and the model of Conduit's
`updateWith` escaped through `Cmd.map`'s function, research report 143); a `partsOf` deeper than 8 claims nothing (the parts are not apart); `isView` deeper
than 4 is no view (its answer is kept); an alias of `sender` deeper than 8 is no sender (a message
sent through it is not a demand, and it is never `own` anyway, rule 13); a frame nested past 200 or a group of local functions past 16
rounds gives up (§3.3); an evaluation of expressions nested past 1 024 gives up (`Check.max_eval_depth`;
*amended 2026-12-23*: the walk recurses for each nested expression, and the compiler on WebAssembly
runs on its host's call stack, which `run/WideIdiv`'s chain of 4 095 calls overflowed in Node 24, so one
bound on every target keeps the verdicts the same); a group of declarations past 64 rounds is a `limit` line that names the member first by name, and none of its members
publishes a contract (a round's contract that is not the last says less than the group does, and a limit
line of a module outside the app is no error, so an importer would read it). A limit line of a declaration
points at its name (`Check.declLimit`; research report 141: every limit line pointed at the module's
first instruction, an unrelated declaration). A type with more than 4 096
locations (`Loc.max_layout_entries`: a location for each path of labels, so `( x, x )` nested 32 times
has 2³²) has the layout of one summary location of a type variable; the module then authorises no write,
publishes no contract and no derived fact, and its report has an `ownership_limit` line naming the limit
(`Loc.Table.over`, `Check.checkModule`), the first type cut and the declaration that met it, at the
type's name when the module declares it, else at the declaration's (`Check.overLimit`; the declarations'
budgets are made in the order of their names, so the declaration does not depend on their order when it
is the budgets that meet the type): a loud refusal, never a cut toward "holds nothing". No
other declaration of the module is walked after a type passes the limit (`Mod.stopped`, research
report 131: 5 000 `==` sites over 5 000 recursive types walked on to the module budget, 6.5 s). *Amended 2026-12-23 (#1640, the manager's call):* a limit of a program's module that can make no
write demand (no record update, no list spread, no markup, and no call of another module's code that
may write what it is handed, renew a cell, park its fiber masked or lent, or host a writer or a reader
in another fiber: `Check.writesNothing`; on a chain that copies records, a record update and a write of
a field slot are none) judges no write away, so its `ownership_limit` line
is not reported and the module checks. The cap is not raised, and what the limit touched still publishes
nothing (a declaration past its budget, every declaration after a type past the layout limit): an
importer reads each such export as unknown code, so a write through one is refused. A
principled layout exists — the repeated halves of a type past a bound given one summary location for each
object place below them, as the deep level of a cycle has (§4.1) — and is not built (research report 120
§2). Evidence and the rows of derived methods are walked each term once (`Edges.termsEdges`), so a
doubling evidence term costs its distinct nodes and has no limit. The answer of each derived row of the
module (what the methods it calls can do, at any depth) is kept until a contract that it read changes
(`Mod.rowInfo`), so a row's body is read once for each such contract and each read counts; another
module's facts are found by a binary search (`Contract.derivedFact`). None of these is a hole; each is a
prototype's constant, and R-7.4 asks that each become a loud `ownership_limit` before the checker leaves
the prototype stage.

**The lost answer of a held function is walked once at a time** (*added 2026-12-21, #3054*;
`Frame.heldLost`, `held_lost_active`). The lost answer of a function held in a value (§6 rule 2, *A
function held in a value*) reads what the use hands it, and that can be the answer of a function
parameter whose argument is that answer again (`y = g (g [])`, then `o.run y` with `o.run` a field):
the walk read the same lost answer inside itself at a greater depth each time, the depth was part of the
memo's key, and the check never ended (memory, then a stack overflow, no limit). A lost answer read
inside its own walk, one past a depth of 32, and one past the budget (each is a step) is the lost answer
of the use (`lostAnswer`: `outside`, what the function captured and every cell the use hands in
sight), which holds every cell its supplies name. The other mutually recursive readers of an answer are
bounded by a depth already: `handedAnswer` and `answerOfCode` (8, the lost answer), a parameter source
at an inner use in `resolve` (12), `answerOf` over the arms of a join (a join's arms are made before
it, so no cycle), `answerOfHeld` and `answerOfParam` through these, and each step of `resolve` and `answerOf` ticks the budget.

### 8.1 Runs that share their history

*Specified 2026-12-29 (#3298), not built.* Slice 2 (#3312) makes the segments of this section and
changes nothing. Slice 3 (#3313) converts the readers, one group at a time, in the order of
`plans/shared-runs-readers.md`. Until slice 2 lands, every run is flat, as the rest of §8 says. Each
rule here is stated so that the flat run stays the definition: a segment is a way to hold a run, and
every answer read from segments is the answer of the flat run. *Amended the same day* (*Amended
2026-12-29: what a profile of the chains found*, at the end of this section): items 3, 4, 5, 7, 8 and
11, rule B, and the order of slice 3.

**Why.** A chain of `case`s on helpers that write the record they are handed (`b₂ = case apply b₁ k of
Ok nb → nb; Err p → { b₁ | log = List.push b₁.log p }`, §8 *A later read leaves out the runs that are
old for the write*) gives each line's record a new name. The run of that name holds every older name of
the record's cells (§5.1: a write of the new name is a write of each old name, so the old names must be
in the run). So at line j the run holds about 8j atoms, by design. Each line passes over that history
tens of times: the call's answer copies it, the `Err` arm's update copies it, the join meets it with
each arm and makes it unique, and the write's set, the operand tests and the later reads read it. Lane
runs418 measured the Result chain (ReleaseFast, `ownership_module`): 29 ms at 32 lines, 107 ms at 64,
a limit from 72 on; with the later-read floors of lane fix416 (not on master), 23, 82 and 159 ms at 32,
64 and 88 lines, a limit from 96 on. Each doubling of the lines costs four times the units. The history
cannot be made shorter. What can change is that each part of it is passed over once, not once for
each line.

**1. A run is made of segments.** A *segment* is one of four kinds:

- **`flat`**: a slice of a store of atoms (`Frame.atoms`, `leaf_buf`, `join_buf`, a walk's list), as
  each run is today.
- **`map(s, T)`**: each atom of segment `s` through the transform `T` (item 3), in order.
- **`cat(s₁, …, sₖ)`**: the atoms of `s₁`, then those of `s₂`, and so on.
- **`kept(s, K)`**: what the function `K` keeps of the atoms of `s`: `uniqueTail`, `uniqueThin`, or
  `uniqueJoin` with its plan of arms (`Seg`), each as §8 states it.

*Amended 2026-12-30 (#3350): a fifth kind, **`part(s, i, n)`**, the `n` atoms of ⟦s⟧ from its place
`i`, which a meeting's split makes (*As built 2026-12-30, slice 7*, at the end of this section).*

A segment is made once and never changes. Its id is the order in which the walk made it; a frame's walk
is one thread, so the id depends on the input alone (`fast-compiler.md` §10). One segment
can be a part of many runs: a run is a DAG of segments, not a tree of copies. The *flat run* of a segment
`s`, written ⟦s⟧, is the list of atoms that its definition gives: ⟦flat⟧ is the slice, ⟦map(s, T)⟧ is
`T(a)` for each `a` of ⟦s⟧, ⟦cat⟧ is the concatenation, and ⟦kept(s, K)⟧ is `K` of ⟦s⟧.

**Rule A: a segment is exact.** Until the declaration passes its budget, ⟦s⟧ is the run that the flat
code makes at that place, atom for atom and in the same order. *Flatten* makes ⟦s⟧ and keeps it for the
segment. It applies the same functions, in the same order, as the flat code does, and its copy is
counted as the flat code counts its copy. A reader that is not converted reads ⟦s⟧. Slice 2 counts
exactly the units of today: the making of segments, maps and summaries counts no unit there, and each
copy, meeting and repeat is counted where flatten does it, as the flat code counts it (`meetRun`'s step
for each atom and lookup for each change of context among them). Item 7's counts apply to a group only
once it is converted. So slice 2 changes no verdict and no limit, and slice 3 can convert one group of
readers at a time. Past the budget the declaration has
given up (§3.3), and nothing that it holds is read for a verdict.

**2. How a run is extended.** Each producer that today copies a run makes a segment that points at the
run it extends. The atoms of its own (an own atom, a fresh root, `outside`) are a `flat` segment.

| Producer | Today | As segments |
|---|---|---|
| `rootLeaves` of a `version`, `derived`, `alias` or `taken` entry | the own atom, then `copyAtoms` of the entry's run (of a `taken` entry, its first `readLen` atoms), with the root as `via`, or one unit where `dropRun` passes over the run; then `outside` where the root holds a cell's contents it does not follow | `cat(flat(own atom), map(entry's run, via fill and via2), flat(outside))`, each part where the flat code has it; a `dropRun` that passes over the run is decided when the segment is read, as today |
| a `taken` entry (`applyAt`, `takenOwn`, `takenAtLiteral`) | the run, `uniqueThin`, then the list's own atoms appended (`own_n`) and, at a literal index, `pos` set on the atoms of the list's root only | `cat(kept(read part, uniqueThin), own part)`, so that `readLen` is the first part; `takenAtLiteral`'s edit reads the root of each atom, so it is no transform and makes a `flat` segment |
| a record update's slot (`recordOf`), a push's storage (`listOf`) | `leavesAs` of the base, every `dead` set to the write's time, `uniqueThin` | `kept(map(base's run, dead := t), uniqueThin)` |
| a tracked root's version (`versionOf`) | `leavesAs` of the value, `uniqueThin` | `kept(value's run, uniqueThin)` |
| a call's answer entry (`applyAt`, `expandSrcs`) | a part for each source: `pairedLeaves`, then `oldNames` (`dead := t`) and `atPositions` (`pos := p`); then `uniqueThin` | `kept(cat(map(argument's run, T), …), uniqueThin)`, a `map` for each part; a location that takes the run of an earlier one (`SharedRun`) names the same segment |
| a join's run (`leavesOwnWalk`, `leafKeep`, `uniqueJoin`) | each live arm's run copied and met with its arm (`meetRun`), a settled arm's as it is; then, below the value the walk started at, `uniqueJoin` | `kept(cat(map(arm's run, meet arm) or the settled arm's run, …), uniqueJoin plan)` below the top; at the top of a walk (`leaf_nest` 1, where `leafKeep` keeps nothing) the `cat` alone, and the caller's own `K` (`uniqueThin` in `versionOf`, `recordOf` and `listOf`; none for `useReaches`' `scratch`) |
| any other value below the top of a walk (`leafKeep`) | its run, then `uniqueTail` | `kept(run, uniqueTail)` |
| an escape of a part of an answer in work (`escapeOnly`, from `expandSrcs` and `answerSrcs`) | `uniqueTail` of that part, in place | `kept(part, uniqueTail)` inside the answer's `cat` |
| a part of a list pattern (`leavesOwnWalk` of a `ref` with `pos`) | `pos := n.pos` on each atom read | `map(part's run, pos := n.pos)` |
| the walk's memos (`leaf_memo`, `join_memo`) | a copy into `leaf_buf` or `join_buf`; a hit copies it out | the segment's id; a hit is the id, and copies nothing |

Two producers edit an entry after `versionOf` made it and before `finishVersion` publishes it as the
root's latest: `renameContents` (`ren := t` on its cells' entries) and `oldAsIn` (a time from other
names). Each replaces the entry's segment with a new one (a `map` for `renameContents`, a `flat` segment
for `oldAsIn`), and never edits a segment, which another run may hold.

At line j of the chain, the record's run is a few segments that point at the run of line j − 1. The
DAG of the whole chain has O(n) segments, and no history is copied.

**3. Transforms.** A transform is a pure function of one atom: it reads no other atom and no state of
the frame. It is made of these overwrites, each of one group of fields, and each with a flag that leaves
the atoms of root 0 as they are (`meetRun` and `atPositions` leave them; `copyAtoms`, a stamp,
`renameContents`' `ren` and `leavesOwnWalk`'s `pos` of a list pattern's part do not):

- **stamp**: `dead := t`, or `dead := none` (`escapeUnplaced`, `escapeHidden`). Of two stamps, the
  later one (the outer) wins.
- **ren**: `ren := t` (`renameContents`). The outer one wins.
- **via fill**: `(via, via_path, via_e) := (r, p, e)` where `via` is `none`. The inner one wins: after
  it, no atom has `via` `none`, so a later fill changes nothing.
- **via2**: `(via2, via2_e) := (r, e)`. The outer one wins.
- **pos**: `pos := p`. The outer one wins.
- **ctx**: `ctx := m(ctx)`, `m` a context map (item 4).

A transform is kept in a normal form: for each group, the overwrite that wins for the atoms of root 0
and the one that wins for the others (an overwrite that leaves root 0 as it is wins only for the
others), or none; and the map of contexts, which no atom of root 0 reads. So `T₂ ∘ T₁` is found field
group by field group, and two paths to a segment that give the same normal form give the
same atoms. An edit that reads other atoms or state is not a transform: `oldAsIn` (an old name's time
from a set of other names), `cellAtoms` (a time clamped to a fixed point's), `renewHandleOf` (a stamp for
the cells of `renew_after`), `tagPaths` (a context that depends on how many ranges hold the atom) and
`demand`'s filter of slot atoms (`list_only`). Each of them makes a `flat` segment from ⟦s⟧, as today.
They are in the code of cells (§13) and of writes, not in the chains.

**4. Contexts.** A context map `m` is `meet(·, arm)` or the composition of such maps. A map is interned:
its id names its parent map and its arm, and the image of a context `c` is kept for each pair `(m, c)`,
made from the image of `c` under the parent with one `meet`. For a segment `s`, `C(s)` is the list of
the contexts of its atoms of a root other than 0, in the order of their first place in ⟦s⟧, kept for the
segment (`C(cat)` is the parts' lists, joined without repeats; `C(map(s, T))` is `C(s)` through `T`'s
map, without repeats; `C(kept(s, K))` is `C(s)`: `uniqueTail` keeps one atom of each name, at the place
of its first, and a name holds its context; `fewReadings` keeps the first reading of each group, and a
group holds one context; `uniqueJoin` leaves out only atoms of root 0). Two maps with the same images on `C(s)` are the same transform on `s`.

**Rule B: the frame makes the same contexts in the same order.** `meet` can make a context (a meeting
of two arms, `both_memo`; a chain of paths, `path_memo`; their join, `mixed_memo`), and its id is its
place in `Frame.ctxs`. `meetRun` makes the meetings of a run at each change of context along it, so the
first `meet` of each context of `C(s)`, in that order, makes a context, and each later one finds it. A
`map(s, meet arm)` segment is made with the images of `C(s)` in the order of `C(s)`: the same `meet`s,
in the same order, as `meetRun` of ⟦s⟧ makes. So `Frame.ctxs` holds the same entries in the same order,
the ids are the same, and an atom of ⟦s⟧ is the flat code's atom field for field. That costs a meeting for
each context of `C(s)`, not a step for each atom. A check that counts no work (§9, `Frame.quiet`) makes
no segment and no map: it reads the segments that the step made, and their images, and builds no
meeting (`quietMiss`), as today.
*Amended 2026-12-29 (#3329):* `both_memo` and `mixed_memo` are gone, and with them `C(s)` and the
images: an arm meeting is two fields of the atom and makes no context, and only a chain of paths
(`path_memo`) still does. Rule B holds of chains alone (§8.1, *Item 3, amended*, and its *As built*).

**5. Readers, and why an answer from segments is the flat answer.** A reader `R` of a run answers a
*query* `q`: the facts it reads that are not in the atoms (for the later-read test: the write's atoms,
`judge_at`, `judge_ctx`, `judge_set`, `judge_probe`, `ctx_filter`, `skip_answer`, the bases of the
answers, and the length of each base it read, since a base can grow while the walk runs; `drop_old`;
`reach_later`). A converted reader reads a segment so:

- **`flat`**: the reader's code of today, on the slice.
- **`cat`**: the fold of its parts, in order: `or` for a test of one atom (`atomsReach`), `and` for a test
  of every atom (`runOld`), the lowest for a lowest time, the first part that answers for a reader of the
  first atom that does something.
- **`map(s, T)`**: `s` with the *residual* of `q` under `T`: what `q` reads of `T(a)`, said of `a`. For each
  field group, where `T` overwrites it and `q` reads it, the residual holds the value that `q` reads there;
  where `q` does not read the group, the residual holds nothing of it. So a stamp `dead := t` makes
  `isOld`'s test of `dead` the constant `t ≠ none and (judge_at = none or judge_at ≤ t)` (`none` is the
  largest time; a stamp `dead := none` makes it *not old*). Where that constant says *old*, a test of a
  holder answers no for `s` at once (one unit: this is `runOld`'s step, now for each segment). Where it
  says *not old*, the residual says that no atom of `s` is old by `dead`, and the `dead` of `s` is not
  read. While a probe is judged, `isOld` reads `ren` too, and a segment is read atom by atom whatever
  its stamp, as `runOld` and `dropRun` take no step while a probe is judged today. A context map `m` makes
  `atomLive` of `m(c)` for each `c` of `C(s)`, and `pairLive` of `m(c)` with each context of the write's
  atoms: lists of answers, one for each context of `C(s)`, not the map. A `pos` overwrite is in the residual of `overlap`, which reads `pos`. A via fill and
  a via2 are not read by `overlap`, `isOld` or `atomLive`, so they are in the residual of a duplicate
  test (`viaApart`) and of no test of a holder.
- **`kept(s, K)`**: `s` itself, for a reader whose answer `K` does not change (rule C). Every other
  reader reads ⟦kept(s, K)⟧ (flatten).

**A memo for each segment**: the answer of `R` for `(segment, q, residual)` is kept while `q` holds. The
residual is interned by its value, the value of what the reader reads of the segment's atoms, and not
by the path that led there. Three facts make the memoised answer the flat answer:

1. **A transform is a function of the atom.** So ⟦map(s, T)⟧ is `T` of each atom of ⟦s⟧, and `R` reads
   `T(a)` only through the residual. Two paths with one residual read the same value of each atom of ⟦s⟧,
   so `R` gives them one answer. The memo keeps that answer, under a key that holds all that it read.
2. **The fold is the reader's own.** A test of one atom, of every atom, a lowest time and a first atom
   are each over a list. The answer over a concatenation is the fold of the answers of its parts, in
   order. So `cat` gives the answer that the scan of ⟦cat⟧ gives.
3. **The kept form changes no answer of these readers** (rule C, and §8 *A run keeps each name of a cell
   once*, *A run keeps few readings of a name*). The atoms that `K` leaves out are names of a cell that
   another atom it keeps covers in time, or readings of a name that a witness it keeps answers for.
   A transform keeps the cover: it gives two atoms of one name the same new fields, so they stay of
   one name, and a stamp gives both one time, so the cover stays (or both become equal). So for the
   tests of a holder and the lowest time, which read no `via`, `R` of ⟦map(kept(s, K), T)⟧ is `R` of
   ⟦map(s, T)⟧ too. **The witnesses are not kept by a via fill or a via2**: after `copyAtoms` gives a
   kept reading that had no `via` the later root's, it can be apart from a `y` that a reading `K` left
   out is not apart from (§8, *A run keeps few readings of a name*: code reader CR36's U1, which is
   not wrong of the flat run, since the flat run is the definition). So a duplicate test reads past a
   `kept` segment only where the transform above it on the path holds no via fill and no via2; else it
   reads ⟦kept(s, K)⟧.

`q` holds while none of the facts it reads changes: for the later reads of one write, while
`finishDemands` judges that write (as `reach_no`); for the writes of one call, while that call's writes
are judged (as `otherLeaves`' kept reads). A walk that read a value whose atoms can grow while it runs
(a function value, a value of no claim: `leaf_wide`), or a root whose `linear` is `undecided`, keeps no
answer, as today. No memo reads a fact of a draft, of a held answer or of the budget. Inside a check that
counts no work (§9, `Frame.quiet`), no reader memo is read or written, no flattened run is kept, and the
producers make `flat` runs as today, so that a check builds nothing that a later step reads by key or by
index (§9's last rows), and `checkUseSettled`'s count of the walk it compares is today's.

**Rule C: the readers that the kept form does not change.** For each, the argument is §8's:

- **The tests of a holder** (`atomsReach`, `atomsReachIndexed`, `overlapIndexed`, `overlapWrite`,
  `overlapAny`, `refReaches`, `entryReaches`, `reach`): each asks whether one atom `x` is not old, is
  live, and overlaps an atom of the write. An atom `x` that `uniqueTail` leaves out has the name of a kept
  atom `k` that covers it (`nameCovers`: `k.dead` is `none`, or no later than `x.dead`; the same for
  `ren`). So `isOld(k)` gives `isOld(x)`, and `k` has the fields that the test reads besides
  (`root`, `path`, `e`, `pos`, `ctx`). A reading that `fewReadings` leaves out is covered in time by a
  reading that it keeps, in the same group (`readKey`, which holds `ctx`).
- **The lowest time of a run** (`runOld`, `RunFact.old`, `RunEntries.low`): every atom of ⟦s⟧ is old for
  a write at time `w` exactly when every kept atom is (each atom left out is covered by a kept one, and
  the kept atoms are atoms of ⟦s⟧). That holds for every `w`, so the lowest `dead` of the two lists is one
  time, and whether one of them has a name that is never old is one answer.
- **The duplicate tests** (`dupOverlap`, `runsShare`, `shareWith`, `partDup`, `viaApart`), **only where
  no via fill and no via2 is above the `kept` segment on the path** (fact 3): they read no time, and
  `uniqueTail` merges only atoms that differ in their times. Of the readings that `fewReadings` leaves
  out, a witness that it keeps is not apart wherever one of them was not (§8, *A run keeps few readings
  of a name*). Where a via fill or a via2 is above it, they read ⟦kept(s, K)⟧. A test that picks its
  method by the length of a run (`partDup`, `deriveLinear`, `runsTwice` and `runsApart` against
  `share_small`) answers the same by either method, so it reads the length of whatever it is handed.
- **The floors of the later-read test** (lane fix416's branch, not on master): a later read is passed
  over where every atom that the test can read is of a root made after each written atom of its group,
  or is old for the write. Each atom left out has the root of the atom that covers it, and is old where
  that atom is old.

These readers read ⟦s⟧, because the kept form is part of what they read: `cellResult` (a handle of one
atom, and a run never goes below three atoms where it had more); `SrcState.old_first` and
`checkOldNames` (the first name made old, at its place); `escapeOnly` (repeats removed in place);
`takenOwn` and `REntry.own_n` (the last atoms of a run); `demand`'s test that two demands at one call
are one (their atoms compared in order; two demands made from one segment are equal without it); the
writers' fixed point (`cellAtoms`, `runWritersFix`); and the safe-build checks that compare runs
(`checkKeptRun`, `checkJoinRun`, `checkSharedRun`); and the readers whose answer turns on the length of
the kept run: `holdsDuplicated` (yes past `share_small` atoms), `argsDuplicated` (its method past
`share_small`, whose answer `applyAt` keeps only where it has at most `share_small` atoms,
`dups_known`). Of these, `demand`'s test and the three of `applyAt`'s duplicated arguments are on the
path of the chains. `demand`'s compares segments first. The length readers may read an upper bound of
the length that a summary keeps (item 6): where the bound is at most `share_small`, the kept run's
length is too, and the reader reads the segments; else it reads ⟦s⟧.

**6. Summaries.** Each segment keeps a summary of fixed size, made from its parts' summaries when it
is made, so a test that a summary settles reads no atom:

- whether it has an atom of root 0, and of which kind (`Zero`, `zeroOf`, `madeOfParts`);
- its lowest `dead` and whether a name of it is never old (`runOld`): the lowest of the parts for a
  `cat`, `t` and *none never old* under a stamp `dead := t`, *every name never old* under `dead := none`,
  and the part's own for `kept` (rule C);
- for each group of the floors (a hash of the root and the entry), the lowest root of the names that
  are never old, and the lowest root and the lowest `dead` of the others: the lowest of the parts for a
  `cat`; under a stamp `dead := t`, every name moves to the old side, with `dead` `t`; under
  `dead := none`, every name moves to the side of the names that are never old;
- a signature of the pairs (root, entry) of its atoms, a set of bits of fixed size: the union of the
  parts' for a `cat`, the part's for a `map` (no transform changes a root, a path or an entry);
- an upper bound of the length of ⟦s⟧: a `flat` segment's length, a `map`'s part's, the sum of a
  `cat`'s parts, a `kept`'s part's (a kept run is never longer), a `part`'s length, and the length
  once flattened.

Under a `map` whose transform rewrites the atoms of root 0 (a via fill, a via2, a stamp, a `pos` of
`leavesOwnWalk`), a part's `Zero.outside` becomes `Zero.other`: `outside_atom` with a field written is
no longer `outside_atom` (`zeroOf`), and `segsApart` reads that.

A summary is the summary of ⟦s⟧, or says less: the signature can have a bit with no atom (a test that
it lets through reads the atoms), and the summary of a `kept` segment is its part's, which answers the
floors' and `runOld`'s tests as the kept atoms do (rule C). So a pair that a summary passes over is one
that the scan passes over, and a pair it does not pass over is read as before.

**7. Work and memory.** A segment that a producer makes counts a unit, and its summary and its context
images count what they read (a unit for each part, a meeting for each context). A reader counts, for
each `(segment, residual)` that it computes, what the flat reader counts for that segment's own atoms,
and for each memo hit what rule D says. Flatten counts its copy and what `K` counts,
as today. Segments, maps, residuals, summaries, kept flat runs and memo entries are bytes that the walk
holds (§8, *What a walk holds has a bound of its own*).

**Rule D: no reading counts more units than the flat reading of the same run.** A converted reader
computes a segment once for each residual that reaches it, and counts no lookup for that first
computation; a later hit counts `Loc.lookup_units`, or what the first computation counted where that
is less. Two residuals of one segment differ in a field that the reader reads, so their atoms are atoms
that the flat run holds apart too, but for two residuals that differ only in whether a stamp makes the
atoms old, and then one of the two is a unit. (A duplicate test reads past a `kept` segment only where
no via fill or via2 is above it, fact 3, so the readings that `fewReadings` thins are not told apart by
a residual.) So the reading counts at most what the flat reading counts, less the repeats and the
copies. A safe build checks the rule (item 9). A shape that the check has not met is
bounded too: where one segment has had 8 residuals for one query, the reader reads ⟦s⟧ for it from then
on (flattened once and kept), so such a reading costs at most a constant times the flat reading. A
program that is judged today and is a limit after a slice of slice 3, in the ledger, a sweep or the
corpus, is a defect of that slice (`CLAUDE.md` rule 10; a safe real program is never newly refused).
A program that is judged keeps its verdict, and a limit can become a judgment.

**8. What each test of a run keeps.** The tests that §8 names, and what each must keep on segments:

- **`copyAtoms`** becomes `map(entry's run, via fill, via2)`. The fill's root is new to the run (a root is
  made once, so no atom of the run has it as `via` or `via2`): no two atoms of the run become one by the
  fill, and its `via2` makes one only of readings that differed in their `via2` alone, which `uniqueThin`
  then merges as today. Past the budget it is `outside`, as today.
- **`meetRun`** becomes `map(arm's run, meet arm)`, with rule B. A settled arm (`armSettles`) is its run
  as it is, with no map. An atom of root 0 meets nothing.
- **`uniqueTail`, `uniqueThin`, `fewReadings`, `uniqueJoin`** become `kept` segments. Flatten applies
  them to ⟦s⟧ as today (rule A), and where `uniqueJoin`'s arms are settled or in the tree (`segsApart`),
  flatten makes each arm's kept run once and joins them, as today. A converted reader reads past them
  only by rule C. The safe-build checks of §9 read ⟦s⟧ as they read the flat run today: `checkJoinRun` and
  `checkKeptRun` for runs of at most 4 096 atoms, `checkOldNames` and `checkAllOld` for every entry they
  check today, with no new limit (§9 says each such entry is checked). They flatten into their own
  scratch and keep nothing (item 5).
- **`atomsReach`** (and its indexed form): a test of a holder, by item 5 and rule C. It reads the base of
  an answer root (`answers[…].base`) as a fact of `q`, which holds while the write is judged.
- **The later-read test** (`finishDemands`, `useReaches`, `useSettled`, `rootReach`, `runsReach`,
  `dropRun`, `drop_old`): each pair reads the read's segments with the write's query. A segment under a
  stamp that makes its atoms old for the write (item 5: `t ≠ none`, and `judge_at` is `none` or at most
  `t`) answers no at once, which is `runOld` and `dropRun` for each segment
  and not for each entry. `reach_no` and the memo of item 5 keep the answers for the later reads of one
  write. The floors read the summaries of item 6. `useSettled`'s units (a step, 1 or 12 units, 8 for each
  entry of a masked read) stay as §8 states them.
- **The index of a write and of kept reads** (`indexWrite`, `WIndex`, `ApartIndex`, `markWrite`): the
  atoms of a write at a root and an entry are those of ⟦w⟧ there. A lookup goes only into the parts whose
  signature has the pair, and through their transforms, and answers what the group of the flat index
  answers. It counts no more than the scan it replaces (`chargeIn`, as today).
- **`deriveLinear` and the duplicate tests between parts** (`expandSrcs`, `answerSrcs`, `callDraft`,
  `holdsDuplicated`): a test of two runs folds over the segments of each. Its memo key is the two
  segments and their residuals, which hold `via`, `via_path`, `via_e`, `via2`, `via2_e` and `pos`. A pair
  whose signatures have no bit in common has no atoms that overlap (`overlap` needs one root and one
  entry). A segment against itself is tested as the flat test tests the two copies of it: its atoms meet
  their own copies.

**9. The checks of safe builds that the slices add to §9.** Slice 2: flatten of a segment is the run that
the flat code makes, atom for atom, for runs of at most 4 096 atoms, the first 64 of each producer in a
frame; `Frame.ctxs` holds the contexts that the flat code makes, in the same order; each summary is that
of a scan of ⟦s⟧, for runs of at most 4 096 atoms; and the stores of segments are in `Frame.quiet_parts`.
Slice 3, for each converted group: the answer read from segments is the flat reader's on ⟦s⟧, and it
counts no more units than the flat reader counts on ⟦s⟧ (rule D), for the first 1 024 readings of a
frame. Each
check counts no work, as the others of §9.

**10. Determinism.** The ids of segments, maps and residuals are the order in which one frame's walk
makes them. No output, contract, diagnostic or unit count reads the order of a memo's table: a memo is
read only by its key. Rule A makes every run that a contract or a diagnostic is built from the one that
the flat code builds.

**11. What makes the chains linear, and what is still to be measured.** At line j, the record's run is a
few segments over the run of line j − 1. A write before line j meets a stamp of a later line at the top
of each segment of line j, so its later reads answer no in a unit for each pair. The walk of line j
makes segments and context images for the contexts of `C(s)`, not for each atom. So each line costs a
constant, if three things hold, and slice 3 measures each: `C(s)` of the history stays small (lane
runs418 counted about 18 contexts in a run of 437 atoms at line 70, mostly meetings of the first and the
last arm); a segment has few residuals for one query (about 4 maps for each segment in the chains); and
no reader on the chains' path is left flat. A reader left flat makes the chain quadratic again, but its
answers stay right: rule A. The pairs of writes and later reads are still about 10 n² in number, a few
units each (runs418: 40 703 pairs at 64 lines; the floors pass over 40 395); at 200 lines that is about
0.4 million pairs, well inside the budget of one declaration. #3298 is done when the five chain forms
check at 200 lines in tens of milliseconds with the verdicts of master.

*As built, slice 2 (2026-12-29, #3312).* Five notes on how items 1 to 9 were built; none changes a rule.

- **The flat run is the segment's kept flattening.** Each producer of item 2 makes its flat run in
  `Frame.atoms` as before, and every reader reads it. The segment is made beside the run from the parts
  of `atoms` that the producer appended: a stack of parts (`Frame.rseg_parts`) follows `atoms` and is
  cut where `atoms` is cut (`atomsTo`). An entry's segment keeps its run's place (`kept_at`), so a
  flattening that reaches it reads the run. Segments count no units and no held bytes, and none is made
  inside a check that counts no work or past the budget. So no verdict, limit or unit count can move.
- **An edit that is no transform of item 3 gives a `flat` segment** of the atoms it leaves: the
  partition by root of `takenOwn` (in place of item 2's `cat(kept, own part)`), the positions by root of
  `takenAtLiteral`, the old names that `oldAsIn` takes from other names, the slot filter of a demand,
  the times of `renew_after`, and the names of a fixed point in `cellAtoms`. A `taken` entry's copy
  (`rootLeaves`) is a flat part too, not item 2's `map(entry's run, …)`. Slice 3 converts a reader of
  such a run only when its segment says more.
- **Rule B's images come from the meetings the flat walk made.** `meetRun` notes each context it met
  and what the meeting gave, and the map segment takes its images from that note, so a segment makes
  no context. That note (`rseg_meets`) is scratch of one step, as `rseg_flat` and the counts of the
  checks are: they are not in `Frame.quiet_parts`, and every store a later step reads is.
- **Item 9's checks.** A check flattens a segment that many parts share once. It is not made when the
  distinct parts below the segment hold more than 65 536 atoms: the segments of
  `bounded-walk-faults/record-dag` are a DAG, and the check without the bound took exponential time.
  The summary is checked to say no more than a scan of the run (rule C reads it only to answer "no").
  A safe build also hashes each entry's run when its segment is made, and checks the hash wherever a
  later run reuses that segment (a copy, `segCopied`; `shareCell`; a location that takes an earlier
  location's run, `rentSegSure`), so an edit of an entry's run that keeps the old segment panics. The 64
  checks are counted by kind of producer (`SegCheck`), coarser than item 2's table: the renewals of
  `renameContents`, `oldAsIn` and the renewals in place share one count. A check the bound skips is one
  of the 64.
- **What segments cost.** Making them counts no units, so a build pays their time and memory outside
  the budgets until slice 3 reads them: on lane runs424's machine, about 20% of the check's time and
  10% of its memory on the chains at 88 lines, and 55% of the memory of `group-rounds-slow.dead`. Runs
  that the walk makes and cuts at once (an escape's scratch) keep their segments for the frame's life
  (#3323).

*Amended 2026-12-29: what a profile of the chains found (lane plan428, #3298).* Slice 3's first group
(the later-read test, #3313) was built as items 4, 5 and 7 say, and it was slower than the flat reader
on every chain form (lane runs425: 216 ms against 95 ms for the Result chain at 64 lines). A profile of
master (`e7fe2706b1`) by caller and by kind of work then showed where the chains' cost is. The table is
in `plans/shared-runs-readers.md`, *The cost on the chains, measured 2026-12-29*. Four facts change this
section. Its items 3, 5, 7, 8 and 11 are amended below. The rules A, C and D and items 1, 2, 6, 9 and 10
stand. Rule B and item 4 stand for the path part of a context alone.

- **The cost is in the producers, not in one group of readers.** On the four Result forms at 128
  lines, the producers (`meetRun`, `uniqueTailIn`, `fewIn`, `copyAtoms`, `leafKeep`, the walks) count
  72% of the units and 74% of the time. The later-read test (group 1) counts 13% of the units and
  10% of the time. The call answers alone (group 3's producers) count 43% of the units and 50% of the
  time. Each part grows four times for each doubling of the lines. At 128 lines, each line calls
  `meetRun` 82 times, `copyAtoms` 81 times and `uniqueTailIn` 73 times, and each call is a pass over
  the O(j) history. So no group of readers is a large share, and a reader that reads segments saves
  nothing while the producers copy the history.
- **Each name of the history has a context of its own, so item 11's first premise is false by
  construction.** `meetArms` keeps two arms of a run: the first one the atom was met with, and the
  last one (§6 rule 7, *A meeting keeps two arms, the innermost and the outermost*; of nested joins,
  the first is the innermost). Each pair is an interned `both` context. At line j the history holds
  the names of lines 0 to j − 1, each with its own first arm, so `C(s)` holds O(j) contexts, and each
  join's meeting makes O(j) new contexts. On the Result chain, `Frame.ctxs` holds 2 919, 11 975 and
  48 519 contexts at 32, 64 and 128 lines (about 3n²), the segments' context lists hold 77 908,
  323 604 and 1 318 804 entries, and almost each atom that `meetRun` meets needs a `meet` and a hash
  lookup of its own (3 594 124 calls of `meet` for 3 623 029 atoms at 128 lines). Under item 4 and
  rule B, a `map(s, meet arm)` segment makes one image for each context of `C(s)`. That is O(j) work
  for each line, whatever the segments share. This is the cost that lane runs425 measured as
  |C(s)| ≈ 61 at 64 lines.
- **Almost every meeting is one transform of two fields.** Of the atoms that `meetRun` met, 99.6%,
  99.8% and 99.9% (32, 64 and 128 lines) were met by the same rule: the first arm stays (or becomes the
  join's arm, where the atom had none), and the last arm becomes the join's arm. That is the shape of a
  via fill and a via2 of item 3: a fill of one field, where the inner one wins, and an overwrite of
  another, where the outer one wins.
- **The `Maybe.map`/`withDefault` chain has a cubic term.** It counts 2.21 M, 13.49 M and 89.50 M
  units at 32, 64 and 128 lines (#2963): 6.1× and 6.6× for each doubling. Its closure path grows 8×:
  0.64 M, 5.69 M and 45.56 M units, 51% of the units and 57% of the time at 128 lines. `reachWalk` of a
  closure under `reach_later` walks each capture again for each write (7 750 walks of 347 atoms each
  on average). The tests of the later-read pairs count 44% of the units. `whole_at` does not apply:
  it is filled only once `finished` is set, after `finishDemands`. A kept list of a closure's atoms,
  keyed by the value and the write's context, had no hit, and neither had a key for the walks that read
  no arm with the write's context: each capture is read through joins whose live arms depend on the
  write (`armLive`). A walk of every arm, filtered at the test, is not the same answer: the check of
  core failed with it.

**Item 3, amended: arm contexts are fields.** The arm part of an atom's context (`splitCtx`'s second
part) is two fields of the atom, the **first** arm and the **last** arm, each an arm of a `case` or
`none`. It is not an interned `both` context. An atom in one arm holds that arm in both fields, which
is the same fact. `meet` reads and writes the two fields by the rules of `meetArms`:

- where the join's arm is around the first or the last arm, the atom does not change;
- where the first arm is around the join's arm, the join's arm becomes both fields;
- else the first arm stays (the join's arm, where it was `none`), and the last arm becomes the join's
  arm.
  *Amended 2026-12-31 (#3425):* but where the join's arm is apart from the first or the last arm, the
  atom goes from the run, and where the join's arm is of the first arm's fact and the last is of no
  fact or of another local's, the atom does not change (§6 rule 7, *A meeting keeps an arm of another
  local*); a segment's summary tells where the second can be (`mixed`), and there the meeting is no
  transform.

`meet`'s test of the path part comes first, as today: where the atom's chain of paths is inside the
join's arm (`chainInside`), the atom does not change. The path part stays an interned chain of
paths, but a context that is a path part and an arm part (`joinParts`, `mixed_memo`, `splitCtx`'s
`mixed_depth`) becomes the path part plus the two fields. `both_memo` goes. `ctxPair` and `ctxLive`
read the two fields as a conjunction, as they read a `both` context now. So the flat run holds the
same facts, and every answer is the same.

Each reader that tests whether a context is a meeting (`both[0] != none`) gets a rule on the fields.
These are `ctxAround`'s test for a meeting, `segUnder`, `joinJudge`, `joinScope`, `jumpOf`,
`ctxOnPath`, `judgeCompat` and `atomHash`. Their answers stay the same. This is a change of the flat
code: after it, rule A compares segments with the new flat code, which makes no `both` context of arms.
The units it counts are not today's (no `charge` for a new meeting, no lookup in `both_memo`). So
slice 1 keeps every verdict of a program that is judged today and makes no such program a limit, and
a limit can become a judgment (rule D's last sentence).

A `map` of a meeting with the join's arm `a` is then a transform of item 3 with two new overwrites:
**first fill** (`first := a` where it is `none`; the inner one wins, as a via fill) and **last**
(`last := a`; the outer one wins, as a via2). The transform applies to a segment only where `a` is
around no arm of its atoms (each of the two fields, and each arm of the atom's chain of paths), and no
first arm and no arm of a chain of paths is around `a`. An arm is never "entered and left" for good:
`caseOf` and `applyArms` enter an arm below an arm of an earlier call. So the test is on the tree of
contexts, not on the order of the walk. The transform applies only where `a` is the arm of a `case`
(`caseArm`): a join's arm that is a path's arm meets the path part (`meetPath`), as today. Two tests
decide it, and each can only say "no" wrongly, which flattens:

- **`a` is around no arm of the segment.** An arm is made after each arm around it (`enterArm`
  appends to `Frame.ctxs`), so where the highest id of the segment's arms (each field, and each arm
  of the chains of paths) is below `a`'s id, `a` is around none of them. Each segment's summary
  (item 6) keeps that highest id: the highest of the parts for a `cat`, with the arms it writes for a
  `map`. The test is exact for the arms made before `a`, and it does not fill up as the history grows.
- **No first arm of the segment is around `a`.** Only the first field decides this (`meetArms` of
  `both(f, l)` with `l` around `a` gives `(f, a)`, which is the transform). The summary keeps a
  signature of fixed size (item 6's kind, a set of bits) of the segment's first arms and of the arms
  of its chains of paths. Each arm's own bits for its ancestors and itself are made once, at
  `enterArm`, so the test does not climb. An arm's ancestors never change once it is made, so a
  signature stays right while the tree grows. The test passes where none of those bits of `a` is in
  the segment's signature.

The history holds a first arm of its own for each name, so this signature fills as the chain grows.
Slice 1 measures its fill on the profile at 128 and 200 lines before it is built on, and it sizes the
signature, or replaces it with an exact test, so that the chains' meetings stay transforms. A safe
build compares each transform with `meet` of each atom (§9 gets that row with slice 1), for runs of at
most 4 096 atoms, the first 1 024 maps of a frame. The quiet path of an arm's meeting (`quietMiss`,
`quiet_missed`, which `checkJoinRun` reads) goes with `both_memo`: a check meets the two fields with
no store to miss.

A map makes no image and no context, so rule B does not apply to the arm part, and `C(s)`, the images
and the meeting notes of slice 2 (`rseg_ctxs`, `rseg_meets`) are not kept. Item 4 and rule B apply to
the path part alone. Item 8's `meetRun` bullet reads so: `meetRun` becomes `map(arm's run, meet arm)`,
the transform where the signatures allow it, else a flattening.

*As built 2026-12-29 (#3329, slice 1): the first-arm test is a depth bound, not a signature.* Measured
before it was built, on the five chain forms at 128 and 200 lines (a build with no budget): a signature
of fixed size fills as the history grows, as this item warned. At 128 lines on the Result form, a test
by 64 bits lets 3.6% of the atoms that `meetRun` meets be a transform, by 4 096 bits 19%; at 200 lines
1.5% and 7.7%. The test that replaces it is exact on these forms: **no first arm and no arm of a chain
of paths of the segment is above `a`'s depth.** An arm around `a` is above it, and an arm at its depth
or below that was made before `a` (the first test) is not `a`. So each segment's summary keeps the
lowest depth of those arms beside the highest id (`SegSum.arm_low`, `arm_max`), and both are a
minimum or a maximum over the parts, which does not fill. On every form at 32, 128 and 200 lines the
depth bound passed exactly the meetings that a climb of each atom's first arm passed, and each of
them was the uniform transform (no meeting it passed gave another atom). It passes 77% of the atoms
met on the four Result forms at 128 and at 200 lines, and 53% and 52% on the arms form. The rest are
meetings where some atom's first arm is around `a`, so they are no transform, and the run is flattened.
Meeting each part of a `cat` on its own, a map where its summary passes, was tried and changed no unit
on any form, so it was not kept. The flattened runs are why the atoms the segments hold rose (2 167 →
418 119 on the Result form at 128 lines) and the peak memory with them (117 → 141 MB). The
profile build of plan428 (no budget), master `bee420f603` against this slice: `Frame.ctxs` holds 4
contexts for each line on every form (513 at 128 lines, from 48 519 on the Result form and 32 771 on
the arms form); `rseg_ctxs` and `rseg_meets` are gone; `meetRun`'s time at 128 lines is a fifth of
what it was (296 → 56 ms on the Result form, 286 → 52 ms on the arms form); the units of the check
fall 22% on the Result form and 13% on the arms form, and no verdict, line or diagnostic of the
corpus changed. An atom is 56 bytes, not 48 (two fields), and the bound of what a walk holds counts
it so.

**Item 5, amended: the residual of the two fields.** A `last := a` overwrite makes `atomLive`'s test of
the last field the constant `judgeCompat(a)`, and `pairLive`'s test of it against a write's atom `y`
the answer of `ctxPair(a, y.ctx)`. Those answers are facts of the query (the write's contexts), one
for each arm `a`, and not of the segment. A first fill makes the same constants for the atoms whose
first field is `none`. The other atoms' first field is read from the segment's atoms or from its memo.
So item 5's "lists of answers, one for each context of `C(s)`" no longer applies to arms: no residual
holds a list that grows with the segment.

**Item 7, amended: a reading counts its visits.** A converted reader counts a unit for each `(segment,
residual)` that it visits, hit or miss, and a unit for each entry it reads to make a memo key or a
residual. Before a reading descends into a segment, it knows a lower bound of the flat reading's units:
a unit for each atom of a lower bound of the length, which item 6's summary keeps beside its upper
bound (a `kept` segment's lower bound is 1 where its part has an atom; a flat reading counts at least a
unit for each atom, an old or not-live atom too). Where its visits reach that bound, it stops and
reads ⟦s⟧ (flattened once and kept). So a reading counts at most twice the flat reading, and rule D's
bound ("at most a constant times the flat reading") holds over every unit, visits included. A
residual and a memo key hold a fixed number of fields: a key of item 5 holds the transform's
overwrites, not an answer for each context of `C(s)`.

**Item 11, amended: what the bar needs.** The bar (the five forms at 200 lines in tens of
milliseconds, with master's verdicts) does not need a constant cost for each line. Master costs about
95 ms at 64 lines and four times as much for each doubling, so about 930 ms at 200 lines: the bar
needs a factor of about 20. The history read once for each line is O(n²) atoms in all, about 160 000
at 200 lines (8j atoms at line j), and that is well inside the bar. What the bar cannot hold is the
history passed over about 80 times for each line. So the order is:

1. arm contexts as fields (no new context for each name and line);
2. each join walked once for each key in the frame (the producers' passes, group 4);
3. the closure path (the cubic term);
4. the readers by their measured share, the call answers first.

The order and each slice's *done when* are in `plans/shared-runs-readers.md`, *The order, amended
2026-12-29*. No slice changes the verdict of a program that is judged today or makes it a limit. A
limit can become a judgment, and the bar needs that at 128 and 200 lines. Each slice is checked by the
corpus, by `run.mjs --mode=both` on the sweeps and by the oracle. Where the slices do not reach the
bar, the choices left change what the checker accepts, for example an old name that gives up its
first arm once the arm's `case` is left. Those choices are the owner's.

*As built 2026-12-29 (#3331, slice 3): the closure path reads kept atoms.* A later read of a closure
tests the atoms of every arm that its floor walked, indexed once by root and entry (§8, *A later read
of a closure reads the closure's kept atoms*). It is not a segment reader: the closure's atoms are
flat, kept once for the frame, and read by key. The profile build of this plan (no budget), master
`09468286e3` against this slice, on the arms form: the units at 32, 64, 128 and 200 lines are 2.00,
11.94, 77.68 and 271.92 M before and 1.41, 6.35, 34.30 and 109.98 M after. The closure path was
34.84 M at 128 lines, 45% of the units, and is 3.18 M, 9.3%: the first read of each closure is
walked (0.43 M), then each pair looks up the keys of the side with fewer, about 100 for each of the
8 128 pairs, since the kept atoms and the write share most of their roots. A test of each key's root
by a bit first was tried and counted more, since nearly every root is on both sides. The other four
forms count the same units at every size. From 64 to 128 lines the units grow 5.4×, not 4.5×: the
later reads that are not closures are about 26 M at 128 lines, 77% of the units, and grow 6×. They
are the reads of the records each line answers, through `rootReach` and the runs of the roots (group
1 of `plans/shared-runs-readers.md`, slice 4). Two ways are open: the same index for every later
read whose floor made a walk, where the atoms of the floor are not the read's atoms for a root read
by its runs (`drop_old`), so the "no" of the index needs its own argument; or group 1 on segments, as
slice 4 plans. A release build still gives the arms form up at the budget at 128 lines, as master
does. On a loaded machine (the lowest of 3, master and this slice back to back), at 64 lines it takes
47 ms, not 86, and its peak memory is 24 MB, not 40; at 128 lines 39 MB, not 77.

*As built 2026-12-30 (#3349, slice 6 of `plans/shared-runs-readers.md`): a later read of a whole
local root reads its kept atoms.* The first of the two ways that the slice 3 note above names, for
the reads of a root by its runs (§8, *A later read of a local root reads the root's kept atoms*). It
is not a segment reader either: the root's atoms are copied flat, once for the frame, and read by
key. The profile build of this plan (no budget), master `82e068f40c` against this slice: the arms
form's units at 64, 128 and 200 lines are 6.23, 33.79 and 108.71 M before and 4.08, 18.93 and
56.94 M after (−35%, −44%, −48%); from 64 to 128 lines they grow 4.64×, not 5.42×, and from 128 to
200 lines 3.01×, not 3.22×. The Result, Maybe, other-module and page forms count the same units at
every size: none of their roots makes a kept list (a root read whole three times, with an atom in its
runs). Two variants were measured and left. Kept
from the second read (`root_walked` 1), the arms form counts 3.99, 18.55 and 55.99 M, but the other
four forms count 1.4% to 2.0% more, since a root read twice pays a copy and an index for one read.
Kept for a read of a part too, the safe check of each "no" (`checkRootKept`) found pairs of the
corpus and of the sweeps whose kept test counted up to 13 times the walk it replaced: a part reads
the runs of its own entries, and the kept atoms are those of every entry. The same check found the
two rules of `keptReaches` that §8 names (no live key; a few live keys of a write that is not
indexed). At 200 lines (the lowest of 3, the two profile builds back to back on a loaded machine)
the arms form takes 359 ms, not 545, and its peak memory is 99 MB, not 69 (1.43×): the copies grow
as n², O(n) atoms for each of n roots, and an indexed copy holds each atom twice (`later_buf`,
`later_ents`). A release build (budget on) now judges the arms form at 128 lines (110 ms, 52 MB),
where master gave up at the budget (156 ms, 39 MB); at 64 lines it takes 29 ms, not 34, and at 200
lines both still give up. The nested arms of `tests/blackbox/check_test.zig` (`nestedArms`) are
judged at depth 10, every push accepted, where master gave up; depth 11 is still a limit. What is
left of the arms form, by lane plan437's profile of its prototype, is about 46 M at 200 lines in the
later-read tests, most of them the index's lookups: a pair reads O(n) keys, since the read and the
write share most of their roots, so the n³ term stays, with a smaller constant.

*As built 2026-12-30 (#3350, slice 7 of `plans/shared-runs-readers.md`): a meeting is a map for
each part that passes.* Item 3, amended, flattened a run whose summary refused the meeting's transform,
and every later segment over that run was flat too. Now the meeting is split (`segMeetSplit`). The walk
keeps the run before the meeting; after `meetRun`, it compares each atom with what the transform gives
it. An atom where the two differ is a *failing* atom. The segment of the met run is a `cat` of a `map`
(the transform) of each part of the run's segment that holds no failing atom, and of a `flat` segment
of the met atoms of each run of failing atoms. The split goes down through the `map`s and `cat`s of the
segment, at most 64 segments deep (`meetDown`). There a `flat` segment is cut at its failing atoms into
`flat` segments of the same stored atoms, and a segment of another kind is cut into `part`s
(`meetCut`). A `part` is never of a `part`: a part of a part is a part of its segment. Its summary is
its segment's, with no lowest time (item 6: a summary may say less). Each map is of atoms that the
transform gives, so the split is exact by construction (rule A), and a safe build compares it with what
`meet` gave, as it compares the other maps (`checkMeet`, §9). It counts no unit: making a segment
counts none. The depth bound of slice 1 stays the first test: a meeting that it passes is one map, as
before, and the walk keeps no run for it.

*Why a fifth kind.* #3350 first said that the split goes down through the maps to the parts of the
history, and cuts a `flat` segment at its failing atoms. Measured first: on the four Result forms, each
meeting that the depth bound refused (2 189 at 200 lines, as on master) was of a `kept` segment, the
`uniqueThin` of a join of two arms of which neither is settled, made before the meeting. Its failing
atom was its first atom (in 11 runs, its first two): the record's own atom, whose first arm is around
the join's arm. The rest of the run is the history, and the transform gives each of its atoms. A
`kept` segment cannot be gone into: `K` is not a transform, and a meeting does not commute with it
(two names that differ in their last arm only are one name after the meeting). So a split through
maps and joins alone left each refused run flat, 1 024 280 atoms at 200 lines, as master did. A `part`
cuts the `kept` segment, and its atoms are shared. A reader that is converted later reads a `part`
as the atoms of its segment that it covers.

*Measured*, the profile build of the plan (no budget), master `e81692cc03` against this slice. The
flat atoms of the segments (`rseg_atoms`, of the largest frame), at 64, 128 and 200 lines:

| form | 64 | 128 | 200 | at 200, a line |
|---|---|---|---|---|
| Result | 102 599 → 1 783 | 418 119 → 3 575 | 1 027 671 → 5 591 | 28 |
| Maybe | 102 471 → 1 655 | 417 863 → 3 319 | 1 027 271 → 5 191 | 26 |
| other module | 102 599 → 1 783 | 418 119 → 3 575 | 1 027 671 → 5 591 | 28 |
| page | 102 603 → 1 787 | 418 123 → 3 579 | 1 027 675 → 5 595 | 28 |
| arms | 12 355 → 389 | 49 283 → 773 | 120 203 → 1 205 | 6 |

Every form counts the same units at every size, and the corpus and the sweeps keep every verdict. At
200 lines on the Result form, 4 356 meetings are split: 2 189 have failing atoms (2 200 atoms), and the
other 2 167 have none, so each is one map. On master those runs were flat, and a flat run's summary is a
scan; here 1 773 of them are `kept` segments, whose summary is their part's, which holds the atoms that
`K` left out (item 6), and the depth bound reads that summary. The longest entry's
run (2 372 atoms) reaches 7 524 segments, of which 1 192 atoms are flat: the history is shared. The
segments' stores of that frame hold 5.7 MB at 128 lines. Peak memory (the lowest of 3, the two builds
back to back, with `bee420f603` of #3337 beside them), at 64, 128 and 200 lines: the Result form 53,
146 and 314 MB before, 49, 124 and 260 MB after (`bee420f603`: 47, 121, 251); the Maybe form 53, 144,
310 → 48, 123, 257 (46, 119, 247); the other-module form 54, 146, 312 → 49, 124, 259 (47, 120, 250);
the page form 60, 152, 319 → 55, 131, 266 (52, 127, 256); the arms form 28, 52, 100 → 27, 50, 94 (38,
158, 532). So at 128 lines the four Result forms are 3 to 4 MB (2.5% to 3.4%) above `bee420f603`. The
segments no longer explain it: an atom is 56 bytes since slice 1, not 48, and `Frame.atoms` (832 043)
and `join_buf` (271 799) hold 8.8 MB more at 128 lines than they would at 48 bytes, less the contexts
that slice 1 removed. The time is the same: 0.36 against 0.37 s at 128 lines and 0.85 against 0.91 s
at 200 on the Result form (a loaded machine).

*Measured 2026-12-30 (#3351, slice 8 of `plans/shared-runs-readers.md`): what a reader of the shared
segments visits.* A counting reader, which no verdict reads, walked the segments of each reading of
the four largest readers of the Result forms (the keep functions of `applyAt`, the operand tests,
the write set, the later-read test) with item 5's amended residuals. No reading costs a bounded
amount a line: at 200 lines the later-read test visits 441 segments a reading (142 at 64 lines), the
keep functions visit 12 but then read ⟦kept⟧ flat, and memos answer about one visit a line. A `part`
of a `kept` segment (slice 7) is a part of ⟦kept⟧, which rule C does not let a test of a holder
pass, so the history is read flat there: 15.6 M atoms at 200 lines against the flat reading's 0.70
M. A keep function is not in rule C, and half the `kept` segments it reaches are under a via fill
and the others hold such a part, so it reads ⟦kept⟧ every time. A query holds one or two readings,
so its memo has little to answer. Read past those rules, the segments cost 3 to 6 visits for each
atom of the flat reading. So item 7's bound would send each converted reading to ⟦s⟧, and slice 3's
readers are not converted: item 11's choices go to the owner, with the plan's numbers (*What a
reader of segments visits, measured 2026-12-30*).

## 9. Checks that run in safe builds

Gated on `std.debug.runtime_safety`, so a drift between this text and the code fails the gates:

| Check | Where | The rule it keeps |
|---|---|---|
| a local is never read before its binding | `evalInner .local`, `capVal` | §3.3 |
| a walk that gave up publishes no contract | `Check.checkModule`, before `publish` | §3.3 |
| `linear` is never read `undecided` | `isLinear` | §4.4 |
| a `later` slot is read through `capVal` only | every `switch` on `Tag` (`unreachable`) | §6.3 |
| `twice` never reaches a supply | `resolve` | §4.4 |
| each `fresh` source the walk put in a supply is named again at publication, escaped where the walk saw it escaped | `supplyOf` | §4.2 |
| root 0 is made once, by `init` | `newRoot` | §3.1 |
| every `switch` is exhaustive | the compiler, every file of `src/own/` | §3.3 |
| every instruction that names code, in a declaration whose code the backend emits, was walked | `Check.checkCovered` | §6.14 |
| every dispatch site that carries evidence, in a declaration whose walk did not give up, of a module within the layout limit (one past it authorises no write), had its evidence judged (`Frame.evidenceAt`), whatever its instruction's form; a site whose only term is its callee is judged by `methodCall` and `type_dispatch` | `Check.checkCovered` | §6.11 |
| the `dom` root keeps a `let` from one render to the next exactly when its `keeps_let` says so | `platforms/browser/zig/dom.zig`, `hoistGroupedKind` | §6.14 |
| the index of a pair's meets says what `locsMeet` says, for layouts of at most 64 entries | `Frame.meetsOf` | §4.1, §6.13 |
| the index of a call map read the other way says what a scan of it says, for maps of at most 64 entries; and the map it is handed is the table's map of the index's key, its pair of layouts (`Loc.cover(sig, own)`, kept once and never changed), since the index is keyed by the pair alone (#2772) | `Frame.coverHits` | §6.2, §8 |
| the scan of an answer's map, the other map read once, says what `answersAt` says, for layouts of at most 64 entries | `Frame.AnswersAt.check` | §8 |
| a run that a read skips as old holds only old names, for runs of at most 64 atoms | `Frame.runReaches` | §5.1, §8 |
| an entry that a write gave a new name (`.version`) keeps its old names beside it, with `dead` set: every atom of the storage of a push or an update is old (`Frame.checkAllOld`), and a location a callee wrote and answers keeps at least one old name where it had any, or a name of its cell that covers the first one made old (code reader CR14's U1; #3058). The check counts no work | `Frame.checkOldNames`, where each such entry is made, before its repeats go: in a renewal through a callee's paths, on each path's run (§8, *A run keeps each name of a cell once*, amended 2026-12-18 and 2026-12-22) | §5.1, §13 item 12 (e) |
| the entries whose runs `rootReach` reads, listed once, are the ones a scan of every entry finds | `Frame.runEntries` | §8 |
| the pre-pass's edges of each declaration are `Edges.declEdges`', each target at its first place, for a dispatch table of at most 4 096 terms | `own/TopEdges.crossCheck` | §8 |
| a location of a frame's result with no source holds no cell in the entry of the result value's own layout that holds its cells (the wide entry above it, `Loc.holes`): its emptiness comes from a rule, not from a reading that had no step for it; the check counts no work. A cell is what an atom stands for, as `finish` reads it (`atomSrcsIn`, `atomCells`), not the atom: a new name of no old cell (a `version` entry whose run is empty, a fold's accumulator that started empty and stayed so) holds none. *#2773: the check counted atoms, and a function that answered such a fold through a name of a generalised type panicked, on every leg and in the build users get on `browser-inline` (`run/FoldEmptyAccAnswered`, `browser/inline/FoldEmptyAccAnswered`)* | `Frame.checkEmpty`, in `finish` | §3.4 |
| a construction at a record's place holds the record's object (a part at the object's step): no rule makes a record of its fields alone, whose slots would hold no cell (a record alias's constructor did); the check counts no work | `Frame.built` | §6.4, §11.2 |
| each location that a reader of a value asks for at another reading than the value's own (`leavesSet`, `argEntries`) is placed in the value's own layout: an entry is at it (the map, or `Loc.all`), a wide entry above it holds it (`Loc.holes`), or the value's own place has its steps and they reach a type of no cell (`Loc.emptyAlong`; a slot, a row and a deep level's member are read by other rules). With `Loc.holes` turned off (research report 146's fault), the first program the gates build panics. The check counts no work | `Frame.checkPlaced` | §3.4 |
| each parameter location that a worded row's word puts in the result (`returned`, `stored`, `aliased`, `builderdone`, `elementof`, `taken`, the elements and storage of `copyof` and its kin, `Record.copy`'s values, a function parameter's answer under `returned`, `stored` or `aliased`) is a source of some location of the result, or has the escape flag: a placement never lands on no location without an escape; and a wide location that `returned` places and does not let escape is held by a wide result location at or above its place, or at its place where the result has no part of no location below it. It reads the words again, apart from the code that placed them. With the escape of `returned` turned off (research report 150's fault), the first program with `returned a → Int` panics. The check counts no work | `Check.checkWordedPlaced`, in `wordedContract` | §6.10 |
| a row whose word puts a wide location of a parameter (a type variable, a `Js.Value`) at a place of the result whose type is not the location's — `returned` or `builderdone` at the same place, `stored` at that place of the result's elements, `elementof` and `taken` an element at that place, `aliased` at any type variable of the result — casts. It reads the words and the types of the store again, apart from the code that marked the row (`castsAt`, `aliasedCasts`). With the types not compared (research report 151's fault: the places alone, which are one for every type variable), the first row of `returned a → b` panics. The check counts no work | `Check.checkWordedCasts`, in `wordedContract` | §3.4, §6 rule 10 |
| every cell of a `Js.Value` that the frame made of parts and read at a type variable, or at a type with one at or below its place, escaped: each leaf of the value is held by an escape of the frame. With that escape turned off (research report 151's fault: `Js.to (Js.array [ Js.from x ])` read at `b`), the first such read panics. The check counts no work | `Frame.checkMadeEscaped`, in `readAtVar` and `narrowed` | §3.4 |
| a summary location of a worded row's result that is not `twice` holds only sources that a word puts there at stated positions, by `statesPositions`, the one reading of §4.4's list that the marker uses too (the same place for `returned`, `builderdone`, `copyof`, `concatenated` and `prepended`'s list; an element location for a value of the element type that `stored` puts beside the one `written returned` list, and for `prepended`'s item; every location for an `exclusive` row's new cells); and a row without `exclusive` (or a cell's handle) names one site for all its new cells. It reads the contract the marker built, after `Contract.normal`, so it checks the marking loop and the sites, not the reading: the two readings of research report 156 disagreed on `stored` beside a `written returned` record, and this check panicked on a row the word validator accepts (research report 157, #2559). With the `twice` of a row turned off (research report 156's fault), or its `fresh` sites split, the first program the checker checks panics (core's `Schema` rows answer new lists of issues with `fresh` alone). The check counts no work | `Check.checkWordedTwice`, in `wordedContract` | §4.4, §6 rule 10 |
| a worded declaration whose body reaches no JavaScript has a walk's contract below its words' contract: every fact a caller reads of the walk (a flag of a parameter location, a source of a result location, `nonlinear`, `casts`, `old_result`, a function parameter's supply, `free`, `called`, `lost`, `ans_escapes`, `rewrites`; and, amended 2026-12-24, its `ans_own`, `within`, `kept_out`, `runs_on`, `defect`, `forks`, `starts`, `before` and `once` (`Fn.runs_once`), the facts of a function held below a parameter, and the body's `runs_on`, `hosts` and `hosts_forked`, `Check.falseFnUse`), the words say too, or something more pessimistic. It runs in **every** build, not only a safe one, and it **refuses**, `false_ownership_word` at the declaration's name, where the other checks of this table panic: a false word is the platform author's mistake, not a drift of this text from the code. It counts no work. An edge to JavaScript counts only where the walk's values let it see a cell the contract describes (a value handed to the call that holds a parameter's location, a root the answer holds, a cast), and an alias is compared with the contract of the function it names. In a module of core, a new cell at a type variable is none where the walk does not cast. Before research report 162 a worded body's contract was its words whatever its walk found; before research report 164 a call of `round` on a `Float` turned the check off, and an alias was never compared (`run/WordedBodyFalse`); before #3161 a body that wrote what its function parameter answers was accepted, and a caller wrote its own list (`run/WordedFnAnswerOwn`, `run/WordedFnFacts`) | `Check.falseWord`, `Check.aliasWord`, `Check.reachesJs`, `Frame.judgeJsSites`, at the end of `checkModule` | §6 rule 10, §7 |
| a row of core outside `Js` whose words name a new cell at a type variable of its result is one of `Check.core_phantoms` (`List.builder`, `Dict.keyIndex`, `Dict.empty`, `Record.copy`, `Task.raceOk`, `Task.timeout`), each of which makes none there: the check of core's worded bodies reads such a cell as none (`Check.phantomAt`). With a row of core that answers a real cell at a type variable, that reading would let a false word of core pass. It counts no work | `Check.checkCorePhantoms`, in `wordedContract` | §6 rule 10 |
| `slotHeld`'s index of a layout's record slots answers what a scan of the layout answers, for layouts of at most 256 entries | `Frame.slotHeld` | §3.4, §8 |
| the index of the escape atoms that `freshSrc` reads, by root and entry, answers what a scan of the escape atoms the question has not tested answers, where at most 256 are new (#2832); the check counts no work | `Frame.freshSrc` | §8 |
| the atoms of an operand's location that a call kept for its later writes are the atoms that a new read of the location finds, with their contexts, and the new read meets no chain of calls' paths that the frame has not made, for the first 256 copies of a call; the check counts no work | `Frame.otherLeaves` | §5, §8 |
| the run that a location of a call's result took from an earlier location of the same entry of the callee is the run that the expansion at its own location makes, as sets of atoms with their contexts, with the same `twice` and `handed`, and that expansion meets no chain of calls' paths that the frame has not made, and that expansion reads nothing of the location and walks to no held function, for the first 16 locations that take each run; the check counts no work | `Frame.checkSharedRun`, in `applyAt` | §8 |
| *Amended 2026-12-30 (#3361):* the run that a location takes from an earlier location is `version` exactly where the expansion at its own location writes (`SrcState.written`), and the run of an expansion that read an empty suffix (`SrcState.suffix_read`) is taken only by a location with an empty suffix (`Frame.noLabelsBelow`); `checkSharedRun` compares the first, and the second is the rule it relies on | `Frame.checkSharedRun`, `Frame.noLabelsBelow` | §8 |
| the atoms that a result entry of a known function took from an earlier entry with the same sources are the atoms that its own sources add, as a set with their contexts, and its sources change no fact of the question's `SrcState` that the earlier entry's sources left (the questions seen and met again, `twice`, `written`, the old names, `beside`, `handed`, the reads of the entry and its suffix, a held walk, the arguments it came from), for the first 64 such entries of a frame; the check counts no work | `Frame.checkAskedAs`, in `answerOfCode` | §8 |
| a source that one walk of a function's renewals resolved once resolves again to the same atoms, as a set with their contexts, each sink's run made unique as that sink makes it, for the first 64 sources met again in a frame, where the first resolve found at most 4096 atoms; the check counts no work *(withdrawn 2026-12-30, #3341: no call renews a cell)* | `Frame.checkResolved`, in `flowRenews` | §8 |
| each kept read of an operand that a write did not mark (no atom at a root and entry of the written atoms) reaches none of them by the test that the write is spared (`atomsReach`, or each pair by `overlap` for a part of the written root), for the first 4 writes of a call that pass few locations and each 64th after them, up to 64 for a call; the check counts no work | `Frame.checkApartWrite` | §5, §8 |
| each run of a root whose runs `runsReach` took in one step is an old name for the write in judgement by the test of one run (`runReaches`), for the first 64 such steps of a frame; the check reads the facts of the runs and counts no work | `Frame.checkRunsOld` | §5, §8 |
| the entries of a part's map that bear a run are the entries of the root's list of runs that the scan of the list tests for the part (the marks of `entriesBelow`), in the same order, for the first 64 such tests of a frame; the check tests no run and counts no work | `Frame.checkPartRuns` | §5, §8 |
| the duplicate test with the pairs that are apart left out (a selection with no selected run; an atom and the part atoms of its group at other entries of its root) answers what the test of each atom against each atom of its group answers, and counts no more units, for the first 16 sets of more than 64 atoms in two runs or more of a module and each 16th after them; the check counts no work | `Frame.checkShareCuts` | §4.4, §8 |
| what `useSettled` said of a later read (it reaches a cell of the write, or none) is what the walk that the pair is spared says (`useReaches`), and the pair counted no more units than a step and that walk count (the same, where it reaches), for each pair that it said reaches, and of the others for the first 2 settled pairs of each write and each 64th after them, up to 1 024 for a frame; the check counts no work | `Frame.checkUseSettled` | §5, §8 |
| a masked later read that left out the runs that are old for the write (`drop_old`) answers as the walk that copies them (`leaves` without the rule, then `atomsReach`), for the first 1 024 entries so read in a frame (each entry of a masked read is one; none while a probe is judged); the check counts no work, and one that reached the budget tested nothing; a value that walk reads at the cells' latest versions (a closure's capture, `capVal`) and that the frame has not made is not built, and the check tested nothing (`cellsNowIn`, `quietMiss`; *amended 2026-12-29*, #3328: before, it was built, and the check panicked) | `Frame.checkDropped` | §5, §8 |
| a run that `thinIn` kept in one pass is what `uniqueTail` and then `fewReadings` keep of it, atom for atom and in order, for the first 256 runs of at most 4 096 atoms in a frame; the check counts no work (*added 2026-12-29*, #3343) | `Frame.checkThin` | §8 |
| a later read that its floor passed over (`floorApart`) reaches no cell of the write, as the walk of the pair says (`useReaches`), for the first 1 024 such pairs of a frame whose walk reads parts of roots alone (`floorWalkMade`: a masked read of a part of a root, or a whole read of parts of roots and of constructions and joins of them), since a pair no step walked may need a node or a location that a check may not build; the check counts no work, and one that reached the budget tested nothing | `Frame.checkFloor` | §5, §8 |
| a later read of a closure that its kept atoms passed over (`keptReaches`, §8, *A later read of a closure reads the closure's kept atoms*) reaches no cell of the write: no kept atom reaches one in a scan of them (`atomsReach`), nor does the walk with the write's context (`leaves`, then `atomsReach`), and the test, its index made once apart, counted at most twice the units of that walk (§8.1 rule D); for the first 1 024 such reads of a frame, none past the budget, and none where the walk would build an entry (`quiet_missed`); the check counts no work. *Added 2026-12-29 (#3331)* | `Frame.checkLaterKept` | §8 |
| a later read of a whole root that its kept atoms passed over (`keptReaches`, §8, *A later read of a local root reads the root's kept atoms*) reaches no cell of the write: no kept atom reaches one in a scan of them (`atomsReach`), nor does the walk of the root's runs (`rootRuns`), and the test, its kept list and its index made apart, counted at most twice the units of that walk (§8.1 rule D); for the first 1 024 such reads of a frame, none past the budget, and none where the walk would build an entry (`quiet_missed`); the check counts no work. *Added 2026-12-30 (#3349)* | `Frame.checkRootKept` | §8 |
| the marks of the reads that are read first, and the marks of the reads of a clash, answer what a scan of their list answers, for the first 64 lookups of each in a declaration's test of its rows | `Frame.hoistsApart` | §11 |
| the first places of two operands of an instruction, from the column made with the parents, give the order that a scan of its operands gives, for the first 64 answers of a frame | `Frame.runsBefore` | §11 |
| the same, for the item that binds a local and the item that holds an update, where a closure captures a field path of the local | `Frame.boundBefore` | §6, §11 |
| the atoms of an indexed write are in the order of root and entry after `placeByKey` put them so; the order of the atoms of one root and entry is not checked here (the unit test of `placeByKey` compares it with the sort alone) | `Frame.indexWrite` | §8 |
| a climb by the jumps of the arms (`ctxUp`) reaches the context that a climb by the parents reaches, where it is at most 64 deep, and `compatible` by the jumps answers what it answers by the parents where both contexts are at most 64 deep; the check counts no work | `Frame.ctxUp`, `Frame.compatible` | §8 |
| the run that `uniqueJoin` made of its arms' runs holds the run that `uniqueThin` keeps of the whole, and each other atom of it is a reading of a name that run holds in the same context (`readKey`), and a meeting with its arm leaves each atom of a settled run as it is, making no chain of calls' paths the frame has not made, for the first 64 such runs of a frame of at most 4 096 atoms; the check counts no work | `Frame.checkJoinRun` | §8 |
| a large block of a walk that is freed or moved (`Check.WalkArena`) is kept to the walk's end, its whole pages closed to reads on Linux (`retire`) and filled with a poison elsewhere and around them, so that a slice of a list held across its growth reads no live data; and the tests that hold a write's atoms, a slice of the list of atoms, find the list where it was when they end (at a call, and for its later reads), so that a release build, which gives the old block back, never reads freed memory there. A check that counts no work makes no index of a write (`wIndexed`) | `Check.WalkArena.free`, `remap`, `Frame.demand`, `Frame.finishDemands` | §8 |
| a run that a join keeps in its first arm's run in place of a copy (the arm's run, kept last in the memo of the walk or of the frame, and the rest after it) is the run that the walk found, for runs of at most 4 096 atoms; the check counts no work | `Frame.checkKeptRun` | §8 |
| the flattening of a run's segment, made of its parts, is the run that the flat code made, atom for atom, and flattening it made no context; its summary says no more than a scan of the run (each pair in the signature, no floor, zero fact or bound above the scan's, no highest arm below the scan's and no lowest depth of an arm above it); for runs of at most 4 096 atoms whose distinct parts hold at most 65 536 atoms, the first 64 of each kind of producer in a frame (§8.1 item 9, *As built, slice 2*); and the run of an entry whose segment a later run reuses is the run the segment was made with (a hash); the check counts no work. *Amended 2026-12-29 (#3329): the contexts of a segment (`C(s)`) went with slice 1 of §8.1's amended order* | `Frame.checkSeg`, `Frame.segCopied`, `Frame.rentSegSure` | §8.1 |
| a meeting of a run with an arm of a `case` that its segment's summary lets be a transform (§8.1, *Item 3, amended*: the first fill and the last of the arm) gives each atom what `meet` gives it: the map's flattening is the run that `meetRun` met, atom for atom, for runs of at most 4 096 atoms whose distinct parts hold at most 65 536 atoms, the first 1 024 such maps of a frame. *Added 2026-12-29 (#3329).* *Amended 2026-12-30 (#3350): a meeting that the summary refuses is split at its failing atoms (§8.1, *As built 2026-12-30, slice 7*), and the segment the split makes is compared the same way.* The check counts no work | `Frame.checkMeet`, in `meetOut` | §6 rule 7, §8.1 |
| no store of a frame counts fewer elements for the bound of what a walk holds than at the test of that bound before, so the bytes of a walk never get smaller; the check counts no work | `Frame.heldGrew` | §8 |
| two contracts of one arity that a round joins have one set of layouts: a join of two others would drop facts the rounds need. A contract of another arity (a local function whose walk found a capture an earlier walk did not) is replaced, and the rounds walk again at the new one. *Amended 2026-12-13 (#2979): this one runs in **every** build and gives up, where the others panic.* Nothing rules the case out by construction (a local function's captures are listed in the order its walk meets them) and no program is known to reach it, so the join answers no contract and the declaration gives up: a local function's (`Frame.solveCodes`) as a walk that gave up does, a group's member (`Check.solveGroup`) with the line `limit …: two rounds of its walk had other layouts`, and the functions two contracts answer (`joinMade`) as no fact of what they answer. Before, a safe build panicked only where the first contract had a flag or a source, and every build answered the second contract where it did not panic, dropping the first one's other facts (a renewal, a function parameter's supply, `switches`), and in a release build all of them, `flag_q` among them. *Amended 2026-12-14 (#2991): and so does one function parameter, or one function held below a parameter, read at two arities or layouts* (`joinFn`): a supply names the locations of one reading, so no union keeps both. Before, every other fact of the two took its pessimistic side and the supply was the first one's alone, so a source of the second, which `escapeSupplies` and `applyMarks` read, was dropped: a cell that did not escape or a handle that was not marked. No program is known to reach it | `Contract.join`, `joinFn` | §6.9 |
| a use of the frame's own function made at the type of one use (`FnDraft.one_type`) is at a type whose parameters and answer are the draft's readings (`sameReading`): a reading of an argument or an answer at a draft of another instance has locations placed nowhere (§3.4). *Added 2026-12-19 (#3030): this one runs in **every** build and gives up, where `checkPlaced` panics.* The scan of a code's text makes the draft of a local named at two instances at the local's own type, and follows a binding of one local to another (§6 rule 2, *A draft is made at one type*), so no program is known to reach it; one that does loses the function there, a call of it answers no claim (`giveUp`), and the declaration gives up. Before, a safe build stopped and a release build dropped the locations, so a write through the answer was judged against no loan of the cell it wrote (`run/PolyLocalInClosureLive`). It counts a step for each reading it compares. *Amended 2026-12-19 (#3034): it runs at a call of a function held below a parameter or a capture and of an early field path too, and every use that hands a draft something reads each entry at which it hands a cell at an entry of the draft (`draftCoversUse`); a use that does not gives up in every build, and safe builds assert that `draftSupply` read every such entry of the use.* | `Frame.otherType`, in `callParam`, `callHeld` and `flowOwn`; `Frame.draftCoversUse` and its assertion, in `draftSupply` | §6 rule 2 |
| the writes and the probes of a frame are made in the order of their times, which `readerSame`'s test (`judgedSince`) reads back from the last of each; the check counts no work *(withdrawn 2026-12-30, #3341, with §13 item 12: no frame probes a cell)* | `Frame.demand`, `Frame.probeCells` | §13 item 12 |
| each closure and each of the frame's own function parameters that a value holds where it reaches a value position (`mention`), or an argument at a parameter of no function type of a call that is no identity's (`heldOutTop`), met the `top` use: an arm of a join or a part of a construction, to a depth of 6 and for the first 256 values reached; the check reads nodes only and counts no work | `Frame.checkMet` | §6 rule 2 |
| a call of a writer of `List`, `Dict` or `Set`, or such a writer named as a value, that the lowering emits from source in a module whose channel publishes its writes (`Hoists.Table.clean`) is one the channel lists: the walk made a line of it and accepted it. A refused line stops the build or empties the channel, so a write the channel does not list is one no line judged, and it would edit its base in place unchecked. *Added 2026-12-23 with `backend.md` §4's slice 2 (*No writer call is unjudged*): in a module whose channel publishes nothing, or with none, the write copies its base at the call (`own/InPlaceWriter.zig`). `List`'s writers joined with slice 3; a later link of a construction or a `++` chain is no write and copies (`InPlaceWriter.links`), and a construction's base call is judged by its root's line.* The check counts no work | `Lower.inPlaceAuthorised`, in `inPlaceWritten` and `inPlaceValue` | §12 item 5 |
| a module that the Driver hands to the walk (one whose check, and each of whose dependencies, reported no error) has its kept types: the walk skips only a module with none, which then has no line, and a skipped module that builds would have none of its writes judged. *Added 2026-12-23 with `backend.md` §4's slice 2.* The check counts no work | `Enforce.walkModule` | §7 |
| each check of this table that counts no work restores every count it could change (the declaration's steps, the module's units, `Loc.Table.units`, the walk's give-up), and builds nothing that a later step reads by key or by index: no entry of the location table (a location, a layout, a projection, a path, a map, a memo's answer; `Loc.Table.no_fill`), no place, and no node, root or memo entry of the frame: each list and map of `Frame.quiet_parts` keeps its length (an answer a check could write into a slot made before it is not compared; no check reaches one today). A walk of leaves inside such a check tags each atom with the context of a join's arm as a step's walk does, but only by a chain of calls' paths that the frame has made (`meetPath` looks it up, an entry of `Frame.ctxs`): it builds none, and where the chain is not there the atom keeps its chain and the miss is noted (`Frame.quiet_missed`). *Amended 2026-12-29 (#3329): a meeting with an arm of a `case` writes the atom's two arm fields (§8.1, *Item 3, amended*) and builds no entry, so it has no miss; before, it was a meeting of two arms, looked up the same way.* The two checks that compare a run a step kept with what they read again (`Frame.otherLeaves`, `Frame.checkSharedRun`) compare the contexts too, and a miss fails them: the step made each chain of its walk. No other check reads an atom's context. *Amended 2026-12-12 (#2972): the walk inside a check tagged no context, so two names of a cell that the step held in two contexts were one name to it, and it kept the one that covers the other (§8, *A run keeps each name of a cell once*, since 2026-12-11); and it grouped the readings of a name across the arms of a join, so a run of 32 atoms or more kept other readings than the step's run (§8, *A run keeps few readings of a name*). A call that writes two operands and reads a third panicked every safe beni: after a chain of six value-giving `if`s (`run/KeptReadChainOfIfs`), and after a record threaded through such `if`s and `case`s, from 2026-12-11 on (`run/KeptReadRecordChainRefused`) and in other shapes from 2026-12-12 on (`run/KeptReadRecordChain`); blind round GL found it in most of its generated form validators.* Nor does it keep a closure's atoms for the reads after `finish` (`Frame.whole_at`). A check that reads again what a step read walks it by that step's route: `Frame.checkMadeEscaped` reads a join arm by arm, each at its own place, as the escape it checks did (`Frame.madeLeaves`). Before, it read the join whole, at the join's place: where a `Js.Value` was made in two `if`s in a row it built the meeting of their arms, and where an arm was a list (`if c then Js.from [ x ] else Js.null`) a map of the two layouts, and safe builds panicked (`run/JsJoinAtVar`, `run/JsJoinOfList`; master's `browser-inline` code reaches the first in every build). A later lookup of an entry a check built would be free in the safe build and counted in a release build, so the two would read the budget differently. So a safe build reaches a release build's verdicts, limits included; a check that would build such an entry panics | `Check.Mod.quiet`, `Frame.quiet`, `Loc.Table.building` | §8 |
| a walk of a module whose cache key names no markup setting (one that is no platform's, writes no markup, is not the vocabulary module, builds no record with a `view` field and imports no platform module at any depth) reads no value of the markup type, and the lowering keeps no part of it (amended 2026-12-23) | `Check.Mod.isMarkup`, `Enforce.walkModule` | §7.1 rule 2 |

## 10. What the kernel costs

Report 117 §4 lists each real write the kernel refuses that the previous code accepted, with the fact that
would win it back. The owner's standing rule is that a safe real program is never refused, so each is a
finding, not a result.

*Refreshed 2026-12-22.* Report 117 is the cost of 2026-11-12. Today's figures are these:

- **The ledger** (`bench/ownership-ledger.mjs --roots=real`): of the 1 685 write sites in the real
  roots (the examples, the bench apps, `core/` and the platforms), the checker accepts 1 653 and refuses 32, on
  the head of research report 171. Each refused site is a precision loss with an open issue.
- **Every refusal, by root and cause:** research report 166 §3.2 (real applications, core and the
  platforms, the test platforms, the positive fixtures), with §9's appendix of each refused positive
  fixture. §5.1 there is the precision that real programs still need.
- **Time:** the ledger's pass and the sweeps' timings (research reports 166 §5.3 and 171 §3 to §4):
  the slowest accepted module of the last round sets checked in under 0.6 s, and the slowest check of all
  in under a second.
- **The soundness evidence:** research report 171, the two clean round sets.

## 11. Records written in place

*Added 2026-11-15 (research report 142). The owner, the same day: a record update that the checker
accepts writes its base's own object, as JavaScript does; a write it cannot show safe is a compile
error with a copy fix (`Record.copy`), as a list's is (`backend.md` §4). No copy is a fallback.*

A record is judged by the principle of §1 and the write rule of §5, unchanged: its object is a set of
cells, and an update is a write of some of them.

1. **A record's field slots are cells** (`Loc.addSlots`, `Loc.Kind.field`). A record type has one
   location for each field it names, the slot that holds that field's value: `.f=` at the record's
   location, beside the locations of the field's value (`.f`, `.f[*]`, …). A slot is single unless it
   is below an element step or in the deep level of a cycle, where the slots of one field of every
   record of the cycle are one summary location (two cells under one name, the pessimistic side). A
   field that a row holds is the row's: the row's location, a type variable, names every object below
   it, slots included (`Loc.within`, `Loc.cover`). A slot is no step of the place graph; a layout's path
   to it ends in the field's step with `Loc.slot_bit` set (`abstractPath`).
2. **A record literal makes its slots** (`Frame.recordOf`): a construction of its field values, as a
   tuple's is, and one more part, the object, a root the frame made whose slots are `own` (§4.3). The
   construction keeps each value as it is, so a `join` keeps its arms (§6.7). A record alias's
   constructor applied (`P n [ 1 ]`) is the literal it stands for, and makes the same value; used as a
   function, its answer's slots are a new cell each (`ctorValue`, §6.4).
3. **An update writes the slots of the fields it names** (`Frame.recordUpdate`). `{ r | f₁ = v₁, … }`
   evaluates `r`, then each value, then writes: a demand (op `update`) of `r`'s atoms at the slots
   `f₁ …`, with each value as another operand (a value that holds `r` would see the store). It reads
   each slot of `r` that it does not name at the same time (the answer holds those fields, and a name
   older than an earlier write of the object reads a slot that changed). *Amended 2026-11-27 (#2657):*
   a slot that it names it writes and reads nothing of: in place the store replaces it, and in the
   copying program the new record takes the new value there, so neither reads the old one. Before, the
   update read every slot, and `{ model | items = [ n ], count = n }` after `next = { model | count =
   n }` refused the first update as read again (`browser/inline/RecordUpdateCompare`). The
   sanitiser's copy reads the same fields (`record(base, values, site)` copies the fields the update
   does not name out of the base, and none that it names, `sanitize_runtime.mjs`): before, its spread
   `{ ...base, f: v }` read a named field that an earlier copy had poisoned, and trapped where an
   in-place run reads nothing. Its answer is the same object: each slot is `r`'s under a
   new name (`version`, §5.1), each field it does not name holds `r`'s part, each field it names the new
   value. An update is not a new object (`makesObject`): a function that answers one answers an object
   that was there before (`Contract.old_result`). An update of a base of no cell (a number read as a
   record) writes an object no cell names, `outside` (§3.4); it made no demand at all before research
   report 148 (`run/RecordPunNumberUpdate`).
4. **A field read is a read of its slot** (`readSlots`). `r.f`, a record pattern's field, and a field
   that a record alias's constructor pattern binds (`P k _`, §6.6) read the
   slot `.f=` of `r` at their time: after an in-place write of `f` the slot holds the new value, so a
   holder that reads `f` after the write is a later read (§5, test 4). A field the write did not name
   reads another cell, and stands. A read of the record whole (a call that reads it, the frame's answer, a
   derived `==` or `compare`, `Js.same`) reads every slot.
5. **A list write writes list cells** (`DemandIn.list_only`): where a callee writes a location of kind
   `list`, a field slot among the atoms (an `unknown` value's, which can be any cell) is no cell of it.
   A part of a root reaches only the slots below it (`rootReach`), as it reaches only its own entries (§4.1).
6. **A message's slots are asked for, as its lists are** (`callDraft`, `sendSlots`). A send asks for the
   cells a write in `update` could edit (§6.11), and `update` writes a message's field slots in place
   where §6.13, *A message a command builds*, makes them its own. So a send asks fact 2 of that rule of
   the slots as of the lists, and keeps them for `sendsBuilt`. The slots are also supplied to `send`
   as to any function parameter: a write of them after the send is refused there (`Fn.rewrites`).
   *Amended 2026-12-13 (#2985):* this item read "handed on, not asked for … `update` never writes a
   message (§6.13)", a premise the amendment of §6.13 of 2026-12-08 withdrew when it made a message's
   field slot `update`'s own; the send still handed the slots on unasked, so a record the model or a
   top-level value held was given up to `update` with no test (§6.13, fact 2, its amendment of the
   same day).
7. **`Record.copy`** has the words `borrowed { r | } → copyof { r | }` (`Contract.record_copy`). A
   direct call reads every slot of its argument and answers a record the frame makes whose fields hold
   the argument's values (`Frame.recordCopy`): new slots, the same values. Its contract says, for every
   other use, that each location of the answer holds a new cell and each of the argument's. v2 read the
   declaration as the `foreign` with no word it was (`own2/Rows.fromWords`, deleted with v2 on 2026-12-22).
8. **The entry** (§6.13): a slot of the model is a model location like any other. The runtime hands
   the model only at the model parameter (`Mod.entryShape`): a consumer's other parameter (a `Url`, an
   event) is a value the runtime made, and its locations are not compared with the model's.
9. **An answered slot is an operand, and no read at the call** (`Contract.flag_a`). Where a body
   answers a parameter's slot (its frame's answer holds it, or a result location has it as a source),
   the contract says that the slot is answered, not that it is read: the caller holds the answer and
   reads the slot where it reads it, after the call (`readBy` reads no location that is only
   answered). A call that writes counts an answered location as another operand all the same (§5, test
   2): one rule for every kind of cell, since a list location the body answers is answered too (and, as
   the checker has judged lists from the start, read). So `g u v = ( { u | a = u.a + 5 }, v )` called as `g q q`
   is refused at the call, as `g u v = ( List.push u 1, v )` is. A location that is only answered is
   compared with W where its cells can be W's (`canShare`: a slot of another field, or a list's cell,
   cannot), so a write of one field does not compare every answered slot of a wide record
   (`otherReaches`, §8).

   *Research report 144: an answered slot had no flag at all, so the call passed test 2, and the
   caller's callers read the answer as the new name of the written cell (§5.1). In place the answer was
   the written object, where the copying program answers the old one; a loop whose state keeps a
   snapshot of one of its own records (`loop (k + 1) { acc | snap = acc.cur }`, then a write of
   `acc.cur`'s field) is the same call.*

10. **A read of a written field, read first** (`Frame.hoistRow`, `runsBefore`; the lowering channel's
   `reads`, `Lower.hoistReads`). A later read of a slot `W` names, through an older name, refuses the
   update by test 4, unless the lowering reads it before the stores: it binds a temporary to the read
   just before the update's stores, after its values, and the read reads the temporary
   (`ownership-checker.md` §31.14, the hoist v1 makes). Then the read is no read after the write: it is
   a read at the update's time, of the old value, which is what the copying program reads. Test 4
   skips such a read, and the update's line carries its row, where three facts hold:

   - **the read is a chain of field reads from a parameter** (`p.f`, `p.a.f`): a field read is pure
     and cannot fail (`language.md` §11.11), so reading it earlier changes no value and no effect, and
     a parameter is bound before any expression of the body runs, so the temporary can read it there;
   - **the update runs on every path that reaches the read, before it** (`runsBefore`): below the two's
     nearest common instruction, the update is in a part that runs whenever that instruction does — a
     call's callee or argument (only the first of a callee the lowering may short-circuit, `&&` and
     `||` being `Basics`' of core), a construction's part, an update's base or value, a field read's
     record, a `case`'s scrutinee, a `let`'s definition — with no `let` block of its own between (its
     own scope), and that part comes before the one that holds the read. No `case` arm, lambda or
     markup (whose holes a lowering can evaluate where it renders) is on the update's side, and none
     of markup on the read's. So the temporary is bound and in scope wherever the read runs;
   - **the read fails test 4 against every accepted write it reaches**, each of which carries the row;
     the lowering binds the temporary at the first it lowers, which is the first to run.
   - **no read with a row is a part of another's chain** (`hoistsApart`): `p.a` and `p.a.f` are two
     reads, and each would be read first at its own update. Where `q = { p | a = … }` replaces `p.a` and
     `r = { (p.a) | f = 77 }` writes the old `p.a`, the whole `p.a.f` would be bound at `r`'s update,
     after `q`'s stores, and read the new `a`. So each update that carries a row of such a pair is
     refused (`run/HoistChainTwoUpdates`; research report 153 §9, the review's fault).

   Any other later read that reaches `W` refuses as before: a whole read, a call, a read through a
   `let` or a pattern of the record, a capture, an update in a `case` arm whose read is after the
   `case` (the deleted v1 placed those; the checker does not yet). *Research report 153: TodoMVC's `changed { model |
   nextId = model.nextId + 1 } (… model.nextId …)`, refused by the checker and accepted by v1 under
   `--records-in-place` (#2517).*

   *Amended 2026-11-27 (#2657).* Two more reads are read first, under the same three facts:
   - **a call that writes a record it was handed** (a demand at a call whose cells are slots, §5,
     `Demand.record`): the read is bound just before the call (phase 0), which evaluates its callee
     and its arguments after, so a read of the old value placed there reads what the copying program
     reads. Before, `( said model "tuple", model.count )` with `said` updating `model.count` was
     refused (`browser/inline/ReleaseCalleeWrite`, the arm `#tuple`);
   - **a captured field path read where its closure is made** (§6 rule 3, *A field path a closure
     captures*), whose closure is made after the write: the whole chain is bound at the write's
     placement, and the closure's reads use that temporary, the row naming the closure
     (`Reads.Read.capture`, as v1's rows do). Its local need not be a parameter: it is one bound, and
     in scope, where the write runs (`Frame.boundBefore`: a parameter; a local an earlier item of a
     `let` around the write binds; a local an arm's pattern binds, for a write in the arm's body).
     The update must run before the place where the chain is read (`runsBefore` against that
     place), and the chain must be in the closure's own text (`lex`). `RecordReadNestedClosure`'s
     arm `#InList` is one: `{ it | n = it.n + 1 }` and then `λs → … it.n` in the same arm.

   *Amended 2026-12-07 (#2827).* An accepted line rests on its rows, so every row of every accepted
   line of a module of the application reaches that module's lowering, whatever the module writes
   itself. A call's row guards a write that the callee makes, and the callee can be in another module:
   a module that updates no record and calls `H.bump q0` (`bump q = { q | k = q.k + 1 }`) still binds
   the read of `q0.k` before the call. Before, a module published the rows of its lines only where its
   own channel listed a write, so that module published none: the read of a closure made after the
   call was bound where the closure is made, after the call, and read the written field
   (`run/HoistReadBeforeImportedWriter`).
11. **A closure writes a field of a record it captured** (*added 2026-11-27, #2657*;
   `Frame.captureSlot`, `captureSlots`, `writesCapturedSlot`). A capture is a parameter of the
   closure's contract (§6.3), so in the closure's own frame a write of a captured record's field slot
   (one in no cell's contents: those are §13 item 11's) passes §5 test 1, is judged there by tests 2
   to 4 against the closure's own holders, and the contract publishes it (`W` at the capture's
   slot), as a parameter's write is. The holder judges the closure where it runs it:
   - **a call of the closure** (`apply`): the captures are arguments, as a direct call's are, and
     each written slot is a demand at the call against the other arguments;
   - **a call whose callee runs it within the call, at most once, as its own argument**
     (`runsWithin` is that call itself, and the callee's `Fn.once` or `Fn.single`): the code reads
     there what its contract reads of the capture, and each written slot is a demand at that call
     on what the frame holds there, against the call's other arguments (not the one that holds the
     closure) and the closure's other captures. Twice in one call, a later run would write in place
     the record an earlier run answered to the callee, which the copying program keeps apart;
     inside another function (a capture of a capture, `Use.inner`), what the functions on the way
     do with it is not judged here; so both are refused (`call`);
   - **any other holder** (the default, a lost use, one that keeps or answers it, a list, markup, a
     spawned fiber): the closure runs at times the frame does not see, and the write is refused
     (`call`).

   *Amended 2027-01-01 (#996): a hand-on to one holder that runs it once.* A walked body's `Fn.single`
   also holds where the body never calls the function itself, loses it nowhere, and hands it to
   exactly one holder: a call, as that callee's own argument (no use above it, no location below the
   parameter), whose callee's `Fn.single` holds and whose contract neither answers nor lets escape
   the parameter (`Draft.self_calls`, `single_hands`, `other_hand`). *The argument:* by induction
   on the chain of hand-ons, the last holder calls the function at most once within its call and
   hands it to no other holder, so each body on the way runs it at most once within its own call;
   and what that run answers reaches the body's answer only through the callee's contract, at the
   places its walk put it, which is what `single` says of the answer. A body that calls the function
   and also hands it on, hands it twice, or hands it to any other holder is not `single`, as before.
   So `Log.annotate`, `span`, `minimum` and `withSink`, each of which hands `work` to `within` and
   through it to `Task.withLogContext`, which calls it once, run a closure that writes a field of the
   record it captured within the call (`browser/inline/LogScopeRecordUpdate`). Before, the hand-on
   made `within` not `single`, and `Log.annotate "k" "v" λ⊤ → ( { model | n = model.n + 1 }, … )`
   in `update` was refused. A helper that hands `work` to one that runs it twice, and one that runs
   it and hands it to one that runs it once, stay refused (`browser/inline/LogScopeRecordUpdateLive`).

   **The order of a callee's runs** (`Fn.before`, `Frame.publishBefore`, `Frame.sights`). An
   argument of that call that is a closure reaching the written record is another operand (§5 test
   2), which refuses the write: the callee can run it after the write. Where the callee's contract
   says that it runs the parameter `i` only before the parameter `k` that holds the writing closure,
   every read of a run at `i` is over before the write, and what the callee still holds of it is
   what its runs leave: the operand at `i` is the closure's captures at the locations its contract
   answers, lets escape, hands to a function, writes or renews or stores in a cell (`capAfter`; a
   location it only reads is not among them; a captured function, a contract that casts and a draft
   are held whole). A walked body publishes `i` before `k` where:
   - every point at which its walk runs `i` is a call that runs it within itself: a call of it
     (`callParam`), or a call whose callee runs it within (`flowOwn` with `runsWithin`);
   - the body keeps `i` nowhere: no escape and no answer of its location, no draft that loses it
     (`Fn.lost`) or holds it past the call (`Fn.kept_out`), no function parameter of the body
     handed it (a supply), no cell's renewal naming it;
   - `k` escapes nowhere but through a holder the walk sees (each such holder is a point of `k`,
     from which it can run `k` at any later time);
   - each point of `i` is at another instruction than each point of `k`, and at an earlier time of
     the walk's clock (§5.3): one call that is handed both can run them in either order.
   A row's `before` is empty, and a join of two contracts keeps what both say. `Task.bracket`
   publishes `acquire` before `use`: it runs `acquire` within `uninterruptible`, then calls `use`.
   *Before, a closure's write of a captured record was refused in its own frame (`captured`), so
   `Task.bracket (λ⊤ → model.count + 10) … λr → ( { model | count = r }, … )` in `update` was
   refused (`browser/inline/BracketInUpdate`).*

   **The answer of the run** (*added 2026-12-11*; `FlatSink.atoms`, `onceWithin`,
   `captureSlots`). Where the holder runs the closure at most once within the call (the case
   above that makes each written slot a demand at the call), the run's answer of a capture is the
   capture as that run left it, and where the run writes it, the written cells under a new name
   (§5.1, `oldNames` at the call), as a direct call's answer of a parameter it writes is: the
   demand at the call is the write those names come after. Before, every answer of a capture read
   as the old cells, `twice`, so `Maybe.map key (bump model _)`, read after the call, read the
   record its run had written (`later-use`). And a holder whose contract never runs the function
   (no call of it, and it neither loses, keeps, answers nor lets it escape: an arm of a callee that
   does not call it, §6 rule 7, *A callee's arms*) makes no write of it: no run writes
   (`run/ArmsOfTwoCalls`).

Every other rule applies to a slot as to a list's storage: a call's contract flags its slots (read,
written, escaped), so a write in a helper of another module is a demand at its call (§6.2); a
capture (but in its own frame, item 11), an answer of a function parameter and a cell's contents are never `own`; a slot that escaped
is never written; a function that writes its parameter's slot is refused where the default holds it
(§6.8: a callback of `List.map` that updates its element, `Ref.update`'s function); markup holds what
its holes read until it is rendered (§6.12), and the platform rule that §6.12 trusts holds of a record
as of a list (`boundary.md` §9.4.8: a runtime keeps no record from a hole, to read or to compare by
identity, after the render; the `dom` lowering's keyed `Show` and `For` break it, #2504);
suspension changes nothing, since a value is evaluated before any store and a slot is a cell like a
list's.

What the lowering does with an accepted update is `backend.md` §4's: `(r.f₁ = v₁, …, r)`, every
value first. The oracle (research report 142) writes each update that the checker accepted in place under
`--lists-in-place`, and under `--sanitize-lists` copies it and poisons, on every older name of the
object, each field whose value an in-place store would change; `Js.same` traps two names of one object.

A build on a chain that writes in place (`boundary.md` §5.2), with no oracle, also gets two facts per
module from the checker's lines, as v1's clean table once gave a build that v1 judged (`ownership-checker.md`
§31.10) (*added 2026-11-27, #2724; until 2026-12-22 the chain also named the checker in its `"ownership"` key*). The first: every `record_update` of the module is an update
that the checker accepted, so the lowering writes each in place (`Check.records_in_place`). Only then does
the lowering trust that an update keeps its base's object: a nested update skips the store of its
field's own object, a callee answers its argument's object, and the write-set pass keeps a model
key's object (`Writes.Input.in_place`). A module with a refused line or a limit, core and the
platforms publish no write, so this fact is false for each of them that holds an update. The second:
the calls at which the checker accepted a write of a record argument in place, which the lowering marks as
stores (`Check.record_calls`, `JsIr.Node.stores`), so that the release optimiser never drops one
whose answer is not read. Neither fact changes a verdict.

## 12. Dictionaries written in place

*Added 2026-11-19 (research report 160). The owner's decisions of 2026-10-17 and 2026-10-25 (#294,
`backend.md` §4, *Ordered dictionaries*): a `Dict` is an array of `[key, value]` entries in insertion
order and a `Map` from each key to its entry, keys are `Int` or `String`, a write the checker accepts
edits the storage, and a write it cannot show safe is a compile error with a copy fix (`Dict.copy`).
No copy is a fallback.*

A dictionary is judged by the principle of §1 and the write rule of §5, unchanged: it is a list whose
elements are its values.

1. **A keyed collection's storage is a list's** (`Bir.OwnKind.keyed`, `own/Source.zig`'s place graph;
   `own2/Groups.zig` until 2026-12-22). `pub equatable keyed foreign type Dict k v` has a place of kind `list` whose one element
   step is its second parameter, the value. Its storage location names the header, the entries
   array, every entry pair and the `Map`: they are one cell to the checker, written together. Keys
   are `Int` or `String` (`checker-v2.md` §37) and hold no cell, so the first parameter has no step.
   A value held in a dictionary is at its element location, and a record or a list held as a value
   has its slots and storage below it, as an element of a list has (§11).
2. **The rows are the checker's** (`core/Dict.beni`). Each primitive is a `foreign` with words, the trusted
   rows of §6 rule 10. The writers `insert`, `remove`, `swap`, `insertAt`, `permute` and the private
   `put` are `written returned` with what they store `stored`; `copy` is `borrowed → copyof`; the
   readers borrow, and `valueFor` and `valueAt` answer `elementof`; `traverseAt` answers `taken`,
   asserted for the loops of the module that read each position once, in order, as
   `List.traverseAt` is; `empty` is `fresh exclusive hollow` (item 8). The words a writer carries were v2's and this checker's
   only (`written`, `stored`, `elementof`, `copyof`), so the deleted v1 read no word on them, and the deleted v2 read a row
   over a keyed place as a `foreign` with no word (`own2/Keyed.zig`): neither judged a write of a
   dictionary, and neither checker authorised one (no lowering read their verdicts on it). Both were
   deleted on 2026-12-22.
3. **A write.** `insert d k v` of a key that is there replaces the value at its position, and of a
   new key appends one; both write the storage and put `v` at the result's elements. `remove` and
   `swap` write the storage and keep the other values; `insertAt` stores one more. Each answers its
   argument under a new name (`version`, §5.1). `update` is walked: `alter (get d k)`, then `insert`
   or `remove`. `map`, `filter`, `partition`, `union`, `fromList` and `toList`, `keys` and `values`
   answer new storage, built by `put` into an `empty` the loop made, or by `List.push`; their loops
   are walked bodies over typed accumulators, where a fold over a type variable read the storage and
   the values as one location.
4. **A key is a position** (§6 rule 10, *A position*). `insert`'s key and `valueFor`'s key carry
   `position`: `get d k` answers the value at `π1@1[π2]`, and `insert d k v` puts `v` at the key's
   position and keeps `d`'s values at the others (`π1@1[≠π2]`), whether or not the key was there.
   So get-then-insert at one key local (#2563) is read at one match, and since 2027-01-01 with the `get` or the `insert` in a helper, on the dictionary or on a field of a record that holds it (rule 10, *A position that crosses a call*, #3085). `remove`'s key carries
   `position` too, a writer with no `stored` value: the value at the key leaves, and the result's
   values are `d`'s at the other positions (`π1@1[≠π2]`). This widens rule 10's *A position*,
   which read the other positions only beside a `stored` value; the fact is the same, of the
   elements that stay. So `update`'s join of `insert` and `remove` holds the value it took out at
   no place but the callback's answer.
5. **Lowering.** The writers of `core/Dict.js` copy: they answer new storage and leave their
   argument as it was, so a build that no acceptance of the checker reaches edits no dictionary a program can
   name: only the private `put` writes in place, into storage the loop that calls it made, as
   `List`'s `Builder` is written (the checker accepts each such write in `core/`). Under
   `Lower.Input.records_checked` (either oracle, or a run that enforces) a call of a `Dict` or `Set` writer that the checker accepted is
   `_sanitize$list` with a site that names it (`Lower.listWriterAt`): `--sanitize-lists` runs the
   writer on a copy of the storage, then poisons the old header and its entries array, so a read
   through an older name traps, and links the two for `same`; `--lists-in-place` moves the written
   storage into the base's header, which every holder of the base sees, and answers the base.
   The walked writers, `Dict.update`, `Dict.sortBy` and `Set`'s, are judged at the call
   (`callsite`) and named to the lowering as writers (`Enforce.callsCoreWriter`), as
   `List.update` is; a writer that takes evidence (`sortBy`) is `_sanitize$listAt`, its base the
   argument after the evidence, and one that may park (its callback waits) is
   `_sanitize$startAt`, the wait, then `_sanitize$settle` with the answer, as a parking list
   write is. A writer answers its argument itself where the write changes nothing: `insert`
   of the value that is there (`Object.is`), `remove` of a key that is not there, `swap` of
   a key that is not there or of a key with itself; this is an answer under a new name as
   any other (`written returned`), and in place the answer is the base in every case.

   *Amended 2026-12-23 (#2569; §7, amended the same day; specified, not built):* this item
   describes the state before `backend.md` §4's amendment of the same date to *Every platform
   edits in place*. From its slice 1, every build enforces, and a platform's or core's refused
   list line stops every build that loads it, not only evidence's and a kept writer's (below, and
   §6 rule 10's *A refusal of evidence stops the build of core*). From its slice 2, the writers of
   `core/Dict.js` edit in place in every build, the oracles' routing above is the sanitiser's
   alone, and "a build that no acceptance reaches edits no dictionary" holds because no such
   build exists.

   *As built 2026-12-23 (#2569, slice 2; `backend.md` §4, the amendment's item 2, *As built*):* the
   writers edit in place, and a write that the module's channel does not accept copies its base at
   the call with `copy` (`own/InPlaceWriter.zig`). The channel of a module of core or of a platform
   keeps its `Dict` and `Set` writes. Under `--lists-in-place` a keyed write is lowered as in every
   build; `settleKeyed`, `listAt` and `startAt` are gone from `inplace_runtime.mjs`.

   *As built 2026-12-23 (#2569, slice 3; `backend.md` §4, the amendment's item 3, *As built*):*
   `core/List.beni`'s writers edit in place too, and the same rule covers them. The channel of a
   module of core or of a platform keeps every list write (`Hoists.isListWrite`) and drops its
   record updates. `--lists-in-place` and `inplace_runtime.mjs` are deleted; the routing above is
   the sanitiser's alone.

   *Every form of a call is routed* (research report 161, #2571). What the checker judges is
   the call of the value the callee names, not its spelling, so the channel names the call
   however it names the writer: a method call (`d.update k f`, `s.insert x`), whose
   dispatch term is the writer, and a call through a local that a `let` binds to the writer
   (`upd = Dict.update`, through a chain of such locals, as `Lower.listWriterOf` follows
   it) (`Enforce.coreCallee`), or through a top-level alias of another module (a platform's
   `pub ins = Dict.insert`, which `Mod.calleeOf` reads as `Dict.insert`; `Lower.coreWriterAt`).

   **A writer value is routed where it is made** (#2574). A writer of `List`, `Dict` or `Set`
   named anywhere but as a call's callee (`apply Dict.insert d`, `w = idW Dict.insert`,
   `(λf → f) Dict.insert`, `idSet Set.insert`, a `let` alias, a platform's alias read as a
   value) is a function that writes wherever it runs, and each place it can run is judged: a
   call of it, however the callee value was reached (an identity's answer, a lambda's, a
   local), applies the writer's contract at that call (§6 rule 2: `call` evaluates the callee
   to the `fnref` and applies it); a call that hands it on flows it to the callee's contract
   for that parameter, a written location it is handed is a demand of that call, a cell the
   callee made and reads after is `supply`; a closure that captured it is judged where the
   closure flows (§6 rule 3, `flowCaptures`); a holder that loses it or keeps it — a record's
   field, a list, a `Maybe`, unknown code, a top-level value of the program — puts it in the
   default location, which refuses a writer (§6 rule 8: `call: a function that writes its
   parameter goes where the checker does not follow it`). A platform's refusals stop no build
   but evidence's (§6 rule 11) and this one: a function that writes, put by a platform where no
   rule follows it (`pub push = idL List.push`), would run in the program through the
   platform's value with no line judging the run, so its refusal stops every build (`Enforce`,
   `kept_writer`); a top-level alias (`pub ins = Dict.insert`) is no such holder, since every
   reader reads it as the writer. So in a module whose every line is
   accepted (`Hoists.Table.clean`), every run of a writer value is a write the checker accepted, and
   the lowering makes the value `_sanitize$writer(site, value)` where the reference is
   lowered (`Lower.reference`, `Lower.routedWriterValue`): every call of it, wherever it
   flows, writes under the oracle. There is no copying form: what no rule judges is refused,
   and the refusal names the fix — call the writer directly, or hand it straight to the call
   that runs it (`Enforce`'s message), or copy (`Dict.copy`). A call through a `let` alias
   keeps its own site (`_sanitize$list` with the writer itself, not the routed alias), so no
   write is routed twice.

   **A writer that takes a callback** (`List.update`, `Dict.update`, `Dict.sortBy`,
   `Set.sortBy`) handed on as a value is routed the same way: where the callee runs it with a
   callback that parks, the value is the suspendable twin and answers a `Task`. Its value is
   `_sanitize$writerWait(site, value, Task.andThen)`: the write runs on a
   fresh copy (`start`), and the base is poisoned, or in place takes the written storage,
   once the answer is there (`settle`, after the wait where there is one), as a parking write
   at a call is lowered. *The first review of research report 161 found the synchronous
   `_sanitize$writer` meeting a `Task`, and the value was left as the plain function, which
   copies; that copying form is gone.*
6. **`Set`** is an opaque box around a `Dict t ⊤`; its writers are walked bodies over `Dict`'s rows,
   and a box written in place is the box whose dictionary was.
7. **A shallow read** (research report 161, #2570). A read is of what a cell holds: a later read
   that sees a write is one that observes the written cell's contents (§5, test 4). Most of
   `Dict`'s primitives never observe a value's contents: `size` reads the entries array's
   length, `has` the index, `keyIndex` and `isIndex` a key or the length (a key holds no cell,
   rule 1), and the writers `insert`, `remove`, `swap`, `insertAt`, `permute`, `put` and
   `copy` move each value by its reference (`cloned` copies the pairs, not the values; `insert`
   compares the value at its key with the one it stores by `Object.is`, and either answer
   leaves at the key the value it was handed, so the compare decides only whether a store of
   the same reference is skipped). The checker's word **`shallow`** on such a parameter says so:
   the row reads the parameter's storage location and no location below it (`Check.wordedContract`,
   `shallowParam`); what the row answers or stores of it is read where the caller reads the
   answer, as before. Lowering accepts it once on a parameter, a value, that the words read
   (`borrowed` or `written`), and keeps it in the checker's column (`own_shallow_word`). So a value
   taken out of a dictionary and written is not read again by `size` or by an `insert` at
   any key: `Dict.size d` after a push of `Dict.get d k`'s list is accepted, a get, a write
   and an insert at one key in a helper is accepted at the helper's write, and `Dict.update`
   with a callback that writes the value it is handed is accepted where nothing reads the
   dictionary after, since `update`'s own `insert` no longer reads the value its callback
   wrote. `valueFor`, `valueAt` and `traverseAt` hand a value out (`elementof`, `taken`) and
   carry no `shallow`. `List.length` is as shallow and is not marked here.

8. **A walked writer's callback** (*added 2026-11-24, #2657*). `Dict.update d k λcurrent → …`,
   called in a fold's callback (`browser/tea/SubscriptionTapFold`), is read as precisely as its
   `get` and `insert` are. Three facts, each derived where it is used:
   - **A supply at a position.** A function parameter's supply carries `Src.p` as a result's
     source does (rule 10, *A position*): `update` hands `alter` `#Just.0 π1@1[π2]`. A caller
     reads it at the positions of its own match for the argument and the index (`Frame.resolve`,
     `atPositions`), at a call (`Use.call`); a captured function's use reads it with no position,
     the pessimistic side. So the callback's parameter is the value at the key, and the cells
     `update` keeps at the other positions (`π1@1[≠π2]`) are apart from it (`posApart`). The
     match's facts are the result's: the list holds each cell once, and one match names one array
     at one index.
   - **A function a walked body runs at most once** (`Fn.single`). A walked body whose walk calls
     its function parameter at most once (`callParam`, each walk of an instruction counted again)
     and lets it flow to no other holder (`flowOwn`: a callee, a closure that captures it and runs
     more than once, a holder that loses it) publishes `single`. A captured cell
     that the function answers is then at one place of the owner's answer for each call, whatever
     made it (`answerSrcs`): the owner's answer holds what the function answers where its own walk
     put it, and its walk derived `twice` there. The function's own walk reads each capture as a
     parameter apart from the others, which its caller does not promise: two captures can be one
     list (`ys = xs`, then `λ⊤ → [ xs, ys ]`), and a capture can be what the holder hands a
     parameter. So the caller compares the atoms of such a capture with those of every other source
     of the location, and of the capture with itself, and where they can be one cell the location
     is `twice`, as before. *The first review of #2657 found six programs where two names of one
     list were captured and written in place twice; they are refused, `run/CallbackRunTwoNamesLive`.* A caller that holds two such answers holds two
     answers of the owner, whose atoms it compares (§4.4). A cell's row keeps its own `once`
     (§13 item 2): what a cell keeps outlives the call, so a capture from outside the run is still
     at two places of the contents.
   - **A hollow row.** The checker's word **`hollow`** on a `fresh` result says that the result holds no
     value of a type variable: `empty : ⊤ → fresh exclusive hollow Dict k v`, and
     `List.builder`'s holes. The row names no new cell at a `var` location of its result
     (`Check.wordedContract`, `hollowResult`), and the location holds none, as `Dict.empty`'s
     values did when it was a top-level value (§3.1). Lowering accepts it once, on a result that is
     `fresh` (`own_hollow_word`), and keeps it in the checker's column; it is a trusted word as
     any other of rule 10. Before, `Dict.empty ⊤` read at `Dict k (k2 × List t)` held one new cell at the
     value, its list and the list's elements, and a fold that wrote the list was refused `disjoint`
     on its own accumulator. The core-only reading of a body's walk (rule 10, *What it does not
     judge*) is unchanged, and so is the walk's reading of `[]`'s element location (#2578).

A walked writer handed on as a value (`applyU Dict.update d`) is a write of `d` at the call: it
is accepted where nothing reads `d` after, its answer read or not, and refused (`later-use`)
where something does, as the direct call is. *Until research report 164 this paragraph said it
was refused wherever its answer was read; blind round AO found it accepted, and the same in
every leg (`apU Dict.update d0`).*

What it does not cover yet: a get, a write of the
value and an insert at one key in one frame, inside a `case` whose other arm answers the
dictionary, is refused at the write where the joined answer's values are read after: the other
arm's values are read as held after the write (`List.get` and `List.set` meet the same
join). A fold whose accumulator holds lists of the items (`[ item, …group ]`) answers one
cell at two places where the items list holds one cell twice, and rule 8 asks the whole answer
to be the function's own. (A fold inside a fold's callback, which answers a value the inner
callee handed back, is read as own since 2026-12-07: §6 rule 8, *A fold inside the function*.)

## 13. Cells written in place

*Added 2026-11-20 (research report 165, slices 1 to 3; #981, #2521). The owner's decision of 2026-10-25
(#981): a `Ref` owns its contents, `Ref.get` answers a loan, and `Ref.update` and `Ref.modify` edit the
contents in place where no loan of them is alive; the fix of a refused write is `List.copy`. No copy is a
fallback: a write the checker accepts runs in place, and one it cannot show safe is refused.*

*Amended 2026-12-29 (#981, the owner's decision; specified, not built).* **`Ref.get` is replaced by a
borrow, `Ref.with`, and the loan above goes with it.** Item 14 is the contract: a cell's contents have no
holder outside the function a `Ref` operation hands them, so every write through a cell is in place and no
frame follows a cell. Items 1 to 13 are the checker as built until slice R3 lands; item 14 says which of
them go in R4.

A cell is judged by the principle of §1 and the write rule of §5, unchanged. What is new is that the
contents of a cell are locations, and that a call can change what a location of its argument holds.

1. **A cell's contents are locations** (`Loc.visit`, `visitEntry`, `deepMember`). A place of kind `ref`
   (`Ref`, `Deferred`, `Task.Fiber`) has a location of kind `cell`, its **handle**, and below the step
   `◆` the layout of its contents: `Ref (List Int)` is `[r, r◆]`. A handle is one array that every name
   of it shares; it is no wide location (`Loc.Kind.wide`): what it holds is at the locations below it.
   The type at `◆` is the cell type's one argument (`Check.typeAt`, `contentsType`). A handle in the
   deep level of a cycle names its contents by no label path apart from the cycle's other members, so
   every other entry of its layout is read as its contents (`Frame.innerOf`, the pessimistic side).
2. **The rows read the cell words** (`Check.cellRow`, `wordedFn`). `cellnew`: the handle is a new cell,
   a site of its own, and the contents hold parameter 0's locations at the same place, which neither
   escape nor are written (`consumed` beside `cellnew` or `cellstored` is no write). `cellempty`: a new
   handle, contents `outside` (`Deferred.make`, `Task.spawn`). `cellread` with `lent`: the result is the
   contents, read and answered (`Ref.get`, `Deferred.wait`, `Task.join`); a loan states positions as
   `returned` does (§4.4). `lentoptional` stays the pessimistic row. `cellwrite` reads the handle and not
   the contents: a store drops them. `cellstored` beside `cellwrite` renews the contents with parameter
   1 (`Ref.set`), and beside `cellcomplete` lets it escape, as before (`Deferred.complete`).
   `cellupdate` and `cellmodify` hand the function the contents `free` (`flag_s`): the row reads them no
   more, and keeps what the function answers in their place, or its answer's second part (`modify`,
   whose result is the first part). The function's answer does not escape. *Amended 2026-11-21:* the
   row runs the function once in each call (`Fn.once`), so a cell the function captured and answers,
   which the holder's frame made in its run, is answered once there and is no cell at two places of
   the contents (`answerSrcs`); one that came from outside the run (a capture of the holder, a
   parameter) is, since the holder's own caller can run it again.
   *Amended 2026-11-22:* what the function writes is of what the row hands it at the written place
   (`ownSupply`, exact as `answerOfParam`'s reading is, for a cell's row alone): a function that
   pushes onto a list of lists writes the outer storage, not the elements, which its own contract
   names apart. Before, the row's function parameter, of a type variable, read every location of
   the contents at each written one, so the contract said that the elements were written too, and
   a writer that pushed a fresh list onto them was refused at its later runs, the fresh list read
   as written in place (`run/CellWriterStoresFresh`; blind round AZ's `cacheFiber` and the
   `Dict` writers of #2594). The call's other operands are still compared with every cell below
   the written place (§5 test 2, `DemandIn.reach`): the function can store there what an operand
   holds, and `List.push d el` with `el` a loan of an element of `d` puts one list at two places of
   the contents, which a later write of the element writes for both (the lane's adversarial
   reviewer, seven programs; `run/CellWriterStoresFreshLive`'s `storedBack`).
3. **Renewal** (`Contract.renew`). *Withdrawn 2026-12-30 (#3341), with `Contract.renew` and `renew_shared`: no frame follows a cell (item 14, *What goes*).
   The text records the rule as it was built.*
   A contract says, per parameter location, what the call leaves there:
   null where it leaves the location as it was, or the sources the location holds from the call on. A
   store renews every location of the cell's contents. A walked body publishes, for each parameter
   whose cells a call renewed, the sources of its latest version at each location of its cells'
   contents (`Frame.publishRenew`), joined with its value at each early return (`?`), whatever the
   value it returns holds (an `Err` of no location returns too), with the claim that one run leaves no
   cell at two locations of them (`renew_shared`, item 5). Two contracts of a
   round join a renewal with the other's, or with the location's own cells where the other leaves it as
   it was, and either's `renew_shared` (`Contract.join`); the rounds start from the bottom contract, so a recursive function's
   renewal names its parameter's old cells too (the pessimistic side). The dump writes `π1◆ :=` and
   the sources. A worded body's renewal is below its words' (`Check.falseWord`): every source of the
   walk's, or the location's own cells where the walk leaves it, the words name there too.
4. **What the frame follows** (`Root.tracked`). *Withdrawn 2026-12-30 (#3341), its tracking of a handle, `Root.tracked`, `Frame.cellResult` and the handle below a part: no frame follows a cell (item 14, *What goes*).
   The text records the rule as it was built.*
   The contents of a cell are known only where the frame
   names every holder of its handle: a parameter's (the caller's hand: the apart-arguments rule,
   item 8, makes two names of one handle one); a call's answer whose every handle location holds one
   handle that the callee made at this call, at no other location, that it did not let escape, and that
   the answer names first: no renewal and no function of the call put it in another holder before
   (`Frame.cellResult`, `Root.cell_root`); and a version of one. Every other root a frame makes holds,
   below each handle, `outside` as well as its atoms (`rootLeaves`): a copy of a handle in a list, a
   record or a call's answer reads what any holder of the handle may have stored. A capture's cells
   are followed as a parameter's are (item 11); an answer's and a top-level handle's contents are no
   cell of the frame (§5, test 1).
   *Amended 2026-12-12 (#2969).* **A list holds its items as they are where it is made.** A record, a
   tuple and a constructor keep their parts as values and read them where they are read, each at its
   latest version (item 5). A list does not: it is a root the frame makes at once, whose element
   locations copy the atoms of its items there (`Frame.listOf`: a literal `[ r ]`, a spread `[ r, …xs
   ]`, an append `xs ++ ys`). So it reads each item and each spread now (`cellsNow`), as a call reads
   its arguments: a handle whose root has a version is copied at its latest, and the list holds, below
   the handle, the contents the version names, beside `outside`. Before, an item was read at its own
   root, the version before the first renewal: after `Ref.set r [ 5, 6 ]` and a write in place of
   `Ref.get r`, `[ r ]`, `[ { h = r } ]` or `[ [ r ] ]` held the contents from before the store, so
   the write had no later reader at the read through the list and was accepted while the list read
   the cell after it (copying `5,6 5,6,9`, in place `5,6,9 5,6,9`). A list's storage, its base's or a
   prepend's, is no item: it is the spread's own, read with it. A value of no claim (`unknownOf`) keeps
   its parts, and `cellsNow` does not read them again, so it reads them where it is made, as a list
   does; no source form was found that reached it with a stale part, so this is the same rule kept
   where a later path could need it. `run/CellHandleInListLiteral` and its live twin,
   `browser/inline/CellHandleInListLiteral` and its live twin.
   *Amended 2026-12-28 (#2589, handles in holders).* **A handle below a part is the root's.** A tracked
   root names every holder of each handle in its layout, not only of a handle at its top: a handle in a
   field of a tracked parameter or capture (`m.world`, `m : Machine`) is a location of that root, and the
   caller's hand covers it as it covers the root's own (the apart-arguments rule, item 8, makes two
   names of it one: `cellsApart` reads two locations of one argument too). So a call that renews the
   contents of an argument that is the part of a tracked root at a path below it (`Ref.update m.world
   f`, `c = m.world` then `Ref.update c f`), or a construction one part of which holds the handle at
   the renewed place, down to such a part (`bump { world = r, n = 0 }`), renews a version of that root
   (item 5), as a call whose argument is the root whole does (`Frame.renewTarget`, `targetInBuilt`).
   The call map is the signature's over the argument's own layout, carried to the root's entries by
   the path (`Path.to_root`) and the projections of the construction (`Proj.up`): one entry of the
   argument, a handle, is at the renewed place, every entry of the root below it is one entry of the
   argument, and no handle is read through a wide entry, as for a root whole; each source of the
   renewal is read at the argument's entry (`targetEntry`), since a source names a location of the
   callee's type, and the root's other entries keep what the root holds now. The moments of a call
   are played on the same target (`playTarget`). A part that the maps cannot carry whole is no target:
   what the call stores escapes and the handle is shared, as before. Before, only a root whole was
   followed: `Ref.update m.world f` stored `outside` in the contents, the contract said the contents
   escaped, and every write of them in place was refused (`unknown`, `later-use`), where the same body
   over a bare `Ref World` was accepted (the Ball machine's frame callback on `browser-inline`, 27
   refusals, #3290). `run/CellHandleInField` and its live twin.
5. **A version** (`Frame.renewHandle`, `versionOf`). *Withdrawn 2026-12-30 (#3341), with versions, the claim `renew_shared` and the read of a closure's captures at the read (`readCapsNow`): no frame follows a cell (item 14, *What goes*).
   The text records the rule as it was built.*
   A call that renews the contents of an argument
   that is a tracked root whole (`ref` of the root, a version of it, or a join of them) makes a new
   root of the same place, a **version**: each location of the renewed contents holds the renewal's
   sources, read as a call's result entry is (`expandSrcs`: a written location the callee answers is
   a new name, `version`, its old names dead from the call on, §5.1), and every other location what
   the argument held. A handle at a summary location holds the contents of many cells, of which the
   call renews one: there the version holds the old contents too. From then on **every reading of the
   root is a reading of its latest version** (`cellsNow`: an argument, a read, the frame's answer, a
   construction's part), and a value taken out of the cell before is a root of its own, which holds
   the old contents: a loan is a snapshot, and a read of it after an update is test 4's later read.
   An argument that is no tracked root whole renews no version: what the call stores escapes, and each
   handle the argument holds there is shared (item 8).
   *Amended 2026-11-22 (blind round BN).* **One value of the renewal at a time.** A renewal is the
   union of what the body leaves in the cell at each return point and in each arm (item 3), and a
   run leaves one of them: an `Undo` arm that moves `present` to `future` and an `Add` arm that
   writes `present` leave the old `present` at one location each, though the union names it at both,
   and the version's `linear`, read off its atoms, said that the two locations hold one cell
   (`disjoint` at the next write of `present`). So a walked body publishes a claim, as it does of its
   result (§4.4, *One value of a join at a time*): `Contract.renew_shared`, true where one value of a
   renewed parameter at a return point holds one cell at two of its locations (`Frame.renewTwice`:
   each value of the join on its own; a version the frame made whole that is `linear` with no
   `twice` entry holds none at two). A worded row's is true: its words state no count. A caller
   reads the claim where it makes the version (`renewHandle`), on the same ground as a result's:
   the call is no run within (`maybe`), the handle is single, neither the callee nor a function it
   is handed casts, and the arguments are apart (`argsApartAt`, `argsSplit`). Then two locations
   of the renewed contents are apart unless one holds the answer of a function parameter, which
   the callee saw as an opaque root, or both are at one wide location of the callee (§3.4); every
   other pair is tested by its atoms (`deriveLinearSplit`). A call that renews the contents with
   the answer of a function it runs once (`cellupdate`, `Fn.once`) reads the function's own claim
   about its result (`!nonlinear`, §4.4) the same way (`answerClaim`): where every source of the
   renewal is that answer, the function is known code that does not cast, its result's layout is
   the contents' own, entry for entry, with no wide entry, and what it is handed — the cell and
   its captures — is apart; an entry of its result that holds the answer of a function it was handed or
   captured (`( g ⊤, g ⊤ )`, `( second v, v.1 )` with `g = second`), which its frame saw as an opaque root,
   is tested by its atoms there too (the lane's adversarial reviewer, eleven programs). A cell at two locations in one run (`{ h | future = List.push h.future
   h.present }`), a value handed or captured that is also in the cell, and a function that casts
   or is unknown keep the test by atoms (`run/CellRenewalArmsApart`, its live twin
   `run/CellRenewalArmsApartLive`). What it does not cover: the writes and the renewal of a body
   are each a union over its arms too, and a caller reads them together, so after `apply r Undo`
   whose `Add` arm writes `present`, a later read of `future` still reads the old `present` as
   written (`later-use`); keeping the arms of a callee apart in its caller is the next step.
   *Amended 2026-11-22:* item 13 keeps them apart: a body publishes its paths, and its caller reads
   the call as a `case` of them.
   *Amended 2026-12-07 (#2779).* **A read of a function value is of its captures at the read.** A
   later read (§5 test 4) is judged once the walk is over, against each write before it, and a
   closure is no root: what it holds is read through its captures, each at its latest version
   (`capVal`). So the reading of a closure that a callee reads, calls or runs within the call
   (`readBy`), or that is read whole, was made where the read was judged, at the cell's last
   version in the frame, not at the version the read saw. Where a later store renewed the cell
   (`Ref.set r [ 55 ]`), the contents at the read were no longer among the atoms read, and an
   earlier write in place of them was never compared with the read (`g2 = List.push (Ref.get r)
   24`, then `callIt λ⊤ → lenS (Ref.get r)`, then the store: one list, read after its write in
   place, accepted). A later `Ref.update` read the old contents itself, and a store in one arm
   kept them in the joined version, so neither showed the hole. Now a read of a value that holds a
   closure also reads, at the read, each capture of each closure in it that holds a part of a
   tracked root (`readCapsNow`): a read of its own, of the whole capture as the judgment reads a
   closure's captures, at the read's time and context. The read through the closure at the
   judgment stays (the pessimistic side). A capture not bound at the read (`later`) is read at the
   judgment only: no run of the closure comes before lowering binds it. The walk reads each value
   once, at no depth bound (*amended 2026-12-12*, #2965): what it does at a value is the same wherever
   it meets it. Before, a value nested deeper than 64 gave the walk up (§3.3), and a chain of 65
   `if`s that each store into a cell in one arm (`if k > i then Ref.set r [ i ] else ⊤`), whose
   version after the chain is a join as deep as the chain, refused a safe module (blind round GG,
   `ifStoreChainSlow`). These
   reads are reads like any other: the contract says that the body reads each part of a parameter
   they reach, so a helper that runs such a closure over its parameter's cell and then stores into
   the cell reads the contents at its entry (`π1◆`), and its caller judges a write made before the
   call against that read (the lane's adversarial reviewer: a helper, a local function, the record
   form, and a chain of 17 closures). `run/CellClosureReadAtStore` and its live twin,
   `browser/inline/CellClosureReadAtStore` and its live twin.
6. **Control flow.** *Withdrawn 2026-12-30 (#3341), its joins of versions and of shares (`joinCells`, `saveCells`): no frame follows a cell (item 14, *What goes*).
   The text records the rule as it was built.*
   The arms of a `case` each start from the versions before it, and after it a root
   whose latest differs between arms is the join of the arms' latest, each in its arm's context
   (`joinCells`, §6 rule 7). A later argument of a call that a lowering can short-circuit
   (`alwaysRuns`: `&&`, `||`) may not run: what it renews is joined with the versions before it. A
   hole of markup can be evaluated where the markup is rendered (§6.12): a renewal there makes no
   version, and is read as one of an argument the frame does not follow.
   *Amended 2026-11-21 (#2594).* The callees a lowering short-circuits are core's `Basics.and` and
   `Basics.or` named directly (`shortCircuits`, as `js/Lower.zig`'s `logicalOp` reads them), and a
   name that resolves to no declaration; every other call runs each argument in order
   (`language.md` §6, *Evaluation order*), so what a later argument renews is the latest version
   after it. Before, every callee of another module or of core counted, and `x + f3 a 3` read the
   cell's old contents after `f3` wrote them (`run/CellWrittenInOperand`). An arm's join keeps its
   context (§6 rule 7, amended): what a later read takes from the arm that did not write is no holder
   of the other arm's write.
   *Amended 2026-11-22 (#2599).* A value read now (`cellsNow`) that is a join whose every arm reads
   now as one value is that value, read alone (`cellsNowIn`). A version of a tracked root reads now as
   the root's latest, so each arm of a join of versions reads as the latest join itself: before, the
   value was a join of copies of it, a level deeper at each reading, and the work grew faster than its
   count (§8). The value alone holds every cell that any copy held; each atom keeps the context of the
   arm of the latest join it was found through, and one the latest found through no arm has none, so
   it is live on every way, where a copy put it in the context of an arm of the old join: the reading
   is as pessimistic or more. The reading of a join of versions at a path is made once in a frame
   (`reroot_memo`, §8).
   *Amended 2026-12-11 (#2964).* **A share is of the arm it is in.** The mark that a handle is
   shared (item 8, `cell_shared`) is state of the cells as their versions are, and it starts each
   arm as they do: a share an arm makes is taken off where the next arm starts (`takeShares`), and
   after the arms the marks are the union of every arm's (`putShares`), beside the join of the
   versions. So in an arm that made no share, a renewal of the cell is followed (item 5) and the
   version names what the arm stored; after the `case` the join holds `outside` in the context of
   each arm that shared, and a later renewal is one of an argument the frame does not follow, as
   before. A mark the arms put back says that the handle is shared on some way, not on every way
   (`cell_shared` against `cell_shared_all`): what the other arms left in the cell did not escape,
   and their versions hold no `outside`. So a later share, on every way, is made again on the join
   (`shareCell`): the contents escape and the version holds `outside` on each way; and a check that
   passes over a shared handle because its contents escaped already (a probe at a switch point,
   the stored contents at a render) passes over only one shared on every way. Before (the
   fix's own adversarial reviewer), the second share found the mark and did nothing: an `if` that
   offered the `Ref` in one arm and stored `l2` in the other, then `Ref.set grec [ { h = r } ]`,
   let `List.push l2 9` be accepted while `grec`'s holder read the cell after. The same holds for the arms of a callee that a caller applies (`applyArms`, §6 rule 7,
   *What a caller does with them*), and for a part that may not run (`&&`, `||`), which is one arm
   (amended 2026-12-12, below). Where the walk runs code on the versions before a
   call and then goes on from the versions after it (`runEnd`, item 12), a share the runs made is
   made again on the versions after (`reshare`): another holder that got the handle holds it on
   every way on. Before, the mark was frame-wide while the versions were restored for each arm:
   where arm 0 offered the `Ref` to a queue and arm 1 did `Ref.set r l2` and then `List.push
   (Ref.get r) 9`, the mark made the store no version, arm 1 read the contents before the `case`,
   with no `outside`, and the push wrote `l2` in place, read after (CR34's `case.live`); a callee
   of the same shape published that its answer was the old contents. The other choice, reading a
   renewal of a marked cell in an arm as the contents plus `outside`, is sound too and loses more:
   every write in the arm that did not share would be refused. `run/CellSharedInSiblingArm` and its
   live twins, `browser/inline/CellSharedInSiblingArm` and its live twin.
   *Amended 2026-12-12 (#2966).* **A part that may not run is one arm.** A later operand of `&&` or
   `||` (`shortCircuits`) is an arm whose sibling is the way it does not run: its versions are joined
   with those before it, and its shares are taken off where it ends and put back as shares on some
   way (`takeShares`, `putShares`), as after the arms of a `case`. The amendment of 2026-12-11 said
   that the marks of such a part stay since its join holds the shared version: true of the share on
   some way, false of the share on every way, since on the way where the operand did not run nothing
   escaped. A later share on every way found the mark and did nothing, so what the cell held on that
   way never escaped: `Ref.set r l2`, then `dyn ⊤ && both (Ref.set r [ 7 ]) (offerB r)`, then
   `Ref.set grec [ { h = r } ]`, and `List.push l2 9` was accepted while `grec`'s holder read the
   cell after (in place `5,6,9`, copying `5,6`; code reader CR35). It was so since cells were first
   written in place (0940798446). Now the later share is made again on the join and `l2` escapes.
   The frame joins versions at three places, the arms of a `case`, the arms of a callee it applies
   (`applyArms`) and this operand, and each now takes the shares as it restores the versions; the
   writers run on the versions before a call (`runEnd`) share again on the versions after. An
   `if` without `else` is a `case` whose other arm is `⊤`. Every other part that runs zero times or
   more than once is no part of the frame's own walk: the rest of a body after a `?` is a return
   point, not a join; a callee, a callee of two arms applied whole, a local loop, a function a holder
   runs (the callbacks of `List.foldl`, `List.map`, `List.any` and `Maybe.map`, the losers of
   `Task.race` and `Task.timeout`, `Task.retry`'s work) are read at the call through their
   contracts, and what such a call shares is shared on the versions at the call, which hold the
   contents of every way to it. `run/CellSharedInShortCircuitLive` refuses each of these forms with
   a later share, `run/CellSharedInShortCircuit` accepts the short-circuit forms with none;
   `browser/inline/CellSharedInShortCircuit` and its live twin are the record form.
7. **What a call leaves in a renewed parameter's cells is read where the frame answers**
   (`noteReturnCells`, `cellReads`), *Withdrawn 2026-12-30 (#3341), with its code: no frame follows a cell (item 14, *What goes*).
   The text records the rule as it was built.*
   at every return point, each early return and the end: the caller
   reads it after the call, as it reads the answer. So a body that stores a value in its parameter's
   cell and then writes the value in place is refused by test 4, as one that answers a value and then
   writes it is (`keep cell g x = y = g x; Ref.set cell y; List.set x 0 9`); and so is one that writes
   its parameter's contents in place and then returns early, on a way where the cell is not renewed
   and still holds the written contents (`run/CellWrittenBeforeEarlyReturn`). A renewal of a written
   parameter that the callee answers is the new name of its cells, as a result's is (§5.1): the
   callee's walk has judged the order of the store, the write and each return. A parameter that no call
   renewed on any way has no renewal: its cells are as they were, and the caller judges a write of them.
8. **A handle with another holder is shared** (`shareCell`). *Withdrawn 2026-12-30 (#3341), with `shareCell` and every share: no frame follows a cell (item 14, *What goes*).
   The text records the rule as it was built.*
   Where the frame no longer names every
   holder of a handle of a tracked root, its contents at that time escape (another holder can read them
   at any later time), and its version holds `outside` as well from then on (another holder can store
   into the cell where the frame does not see); a later renewal of it is one of an argument the frame
   does not follow (item 5). A handle gets another holder where it escapes (`noteEscape`, every escape
   of §5 test 3), where a closure that captured it goes to a holder the walk does not follow (`flowCode`'s
   default and lost uses, item 11; a closure made in a hole of markup, at once),
   where a value of no claim holds it (`unknownOf`), where a function the frame does not know is handed
   it (`callParam`), where another root holds a copy of it (`shareCopies`: a list, a call's answer, the
   renewed contents of another cell), and where a call's arguments hold it at two locations the
   callee's walk read as apart (`cellsApart`, the apart-arguments rule of §4.4). A share makes a version,
   whose runs are atoms of the frame, so it is noted where it is found and made at the next reading of
   a cell (`flushShare`). A handle whose contents have no location (`Fiber ⊤`) has nothing to share.
   "From then on" is on the way the share is on: an arm of a `case` starts from the marks before
   it, as from the versions (item 6, *A share is of the arm it is in*).
   *Amended 2026-12-08 (#2835).* **A handle held below a location of no handle.** A closure reads the
   handle it captured where it runs, not the contents the handle held where the closure was made. So a
   root that holds a handle at a location that is no handle of its own (a closure's location, a type
   variable's) holds the cell, whatever a later store puts in it: a call's answer whose closure
   captured an argument's handle (a helper `mkReader c = λ⊤ → ints (Ref.get c)`, a lambda applied at
   once, a local function, a closure in a pair, a `Maybe`, a record, a list or a `Dict`, one of two
   arms, `Log.span`, `Log.annotate`, `Log.withSink`, an `Err` through `?`), and the renewed contents
   of another cell that such a closure was stored in (by a callee, by the frame's own `Ref.update`, in
   a new cell a callee answers). Each such handle is shared where the root is made (`shareHeld`,
   beside `shareCopies`, in `cellResult` and `renewHandle`). Before, `shareCopies` read only the handle's own locations: the closure's location
   held the handle and the contents at the call, a write of those contents was refused while it lived,
   but the version after the next store named the new contents as the frame's alone, and a write of
   them in place was accepted while the answered closure still read them (`rd = mkReader r`, `Ref.set
   r l`, `List.push l 7`, `rd ⊤`: in place `9,9,7`, copying `9,9`). A function the callee answers that
   a fact names (§6 rule 2, *A function a body answers*) makes no such root: the caller makes the
   closure and follows it as its own (item 11), so a capture is read at its latest version where the
   closure runs (`capVal`), and a write before that run is judged against that read. A capture that
   is a version of a whole parameter or capture, or a join of versions of one (the arms of a `case`),
   is that parameter there (`answersOf`, `wholeOrigin`):
   the callee's answer shares the handle in the callee's own frame, which makes a version, so before
   no closure over a cell was named, and every such answer was the root above. A closure in a
   container, what a callee answers from two arms of which one is no closure a fact names (a partial
   application), what `Log.span` answers (core's own code), an `Err` and a closure
   stored in another cell are shared: a write of the contents the cell holds from then on is refused,
   even where nothing runs the closure again (the pessimistic side). `run/CellAnsweredClosure` and its
   live twin, `browser/inline/CellAnsweredClosure` and its live twin.
9. **A function value that renews a cell it is handed** (`Frame.flowRenews`), *Withdrawn 2026-12-30 (#3341), with `flowRenews`: no frame follows a cell (item 14, *What goes*).
   The text records the rule as it was built.*
   which a holder runs at
   times the frame does not see: each handle the holder hands it there is shared, and what it stores
   escapes (`flowStored`).
   *Amended 2026-12-07 (#2829).* **What it stores there and answers escapes where its answer is read.**
   A cell the function made at the use (`fresh`) is no cell of any holder of the frame but through the
   function's own answer, and the caller reads that answer through the holder (`answerSrcs`): the
   holder's contract names it `answer` of its function parameter, and its renewal of the shared cell
   `outside`. So where the function's contract leaves a source of its answer in the contents of a cell
   one of its own parameters is handed (`storedInParam`) — its fresh cell, or the answer of a function
   it is handed or captured, which the caller resolves on to that function's own cells — the caller's
   reading of that source reads its cells as escaped (`freshAtom`'s escape, `noteEscape`, at the use):
   the shared cell holds them too, and any holder of the handle can read them at any later time (item
   8). A `param` source needs no rule of its own: what the holder hands there escapes where it is
   stored (`flowStored`). Before, the fresh cell read as the caller's own, while the cell's new
   contents read `outside`, and nothing compared the two names of one list: `ff c = (Ref.set c [ 9, 9
   ]; Ref.get c)` run by `apply f c = f c`, then `List.push out 7`, wrote the list the cell still held
   — through two holders, a lambda applied at once, `Log.span`, `Maybe.map`, `List.map`, a fold's
   callback, a function held in a record or a list, a partial application, for a list that a function
   `ff` is handed or captured made (`ff k c = (l = k ⊤; Ref.set c l; l)`), and for a record or a `Dict`
   in the cell as for a list. A direct call is unchanged: the caller follows the cell it hands (item 5)
   and the renewal names the cell the answer names. A capture's renewal is not counted where the frame
   follows the captured cell at the use the answer is read at (item 11); where it shares it instead, it
   is (below). The rule costs precision that a direct call
   does not pay: the answer is refused as escaped even where nothing reads the cell again, since the
   caller does not know which cell the holder ran the function on (#2830). `run/CellFreshThroughHolder` and
   its live twin, `browser/inline/CellFreshThroughHolder` and its live twin.
   *Amended again 2026-12-07 (#2831).* **A capture's renewal counts where the frame does not follow
   it.** The frame follows a captured cell only at a use that runs the closure within a call, where no
   other operand holds the handle and every source of the renewal is a capture, a cell the closure made
   or `outside` (`capturedSrcs`, item 11): there the version names the cell the closure made as its
   answer names it at that use, and one list is one root. At every other use the renewal is shared, not
   followed (`captureCells`' other branch, `flowCode`'s default and lost uses), and the version reads
   `outside`: a holder whose other operand holds the cell (the cell, a list of it, another closure over
   it, a store into it), a renewal that also names the closure's own parameter or the answer of a
   function, a writer, a holder that also answers, keeps or wraps the closure (`runAns f = ( f ⊤, f
   )`, a record, a list, a cell, a spawn after the run), `Task.timeout`, a closure in a list that a fold
   runs. So the caller reads a source of the answer that the closure also leaves in a captured cell's
   contents as escaped, as for a cell it is handed, unless the walk followed that capture at the very
   use the answer is read at, and at no judgment of that use shared it (`Frame.followed_caps`, by the
   use's key, the code and the capture; `storedInParam`). A use whose judgment the walk never made
   counts the capture: the default is the escape. The follow is one closure's: two closures of one
   lambda have one code and two runs of captures, so a judgment names the run it was made for
   (`Code.caps`), and where the other closure meets the same name it is shared (`noteCapture`,
   `followedCap`; *amended 2026-12-08, #2833*: keyed by the code alone, the answer of one closure read
   at the use of another of the same lambda — the holder's other function parameter, `answerOfParam`
   — could take that closure's follow as its own; code reader CR25 found no program that reaches it,
   and the name now rules it out). Before, the amendment above counted no capture, and
   `g = λ⊤ → (l = [ 9, 9 ]; Ref.set r l; l)` run by `hold g r` with `hold f c = (_ = Ref.get c; f
   ⊤)`, by `runAns g`, by `Task.timeout` or by `List.foldl [ g ] [] λh _ → h ⊤`, then `List.push out 7`,
   wrote the list `r` still held — for a list read back with `Ref.get` after `Ref.set`, `Ref.update`
   or `Ref.modify`, a closure run by another closure, a partial application, a pair, a record or a
   `Dict` in the cell, and an answer the holder stored in another cell. The precision cost is #2830's,
   and one more: the cells a closure makes in its runs at one use are one name (§4.2), so where a fold
   keeps the answers of two runs, a write of the first, which the cell no longer holds, is refused as
   the second is. **The same of what it hands a function.** A source of the answer that the function
   hands to a function it is handed or captured, or to one held in a value it is handed (`Fn.supply`),
   can be stored by that function in a cell. Where the caller calls the code itself, it hands those
   functions and judges what they keep at the same use, and the cell escapes there by the name the
   answer reads (`flowStored`). Where a holder runs the code, the functions are judged at another use
   or none, so the answer reads the source as escaped (`handsSrcOn`; the lane's reviewer: `handTo s =
   (l = [ 9, 9 ]; s l; l)` run by `Maybe.map (Just handTo) λh → h (Ref.set r _)`, a closure that hands
   its list to a captured `λl → Ref.set r l`, run by a fold). `run/CellCaptureFreshThroughHolder` and
   its live twin, `browser/inline/CellCaptureFreshThroughHolder` and its live twin.
10. **Fibers.** *Withdrawn 2026-12-30 (#3341), with its code: no frame follows a cell (item 14, *What goes*).
    The text records the rule as it was built.*
    Only one fiber runs at a time, and another fiber can reach a cell only through a holder
    it has. A spawned fiber's body is a closure, so a handle it captures is shared (item 8): its
    contents escape where the closure is spawned, and no write of them in place is accepted in any fiber,
    except by the owner's loan rule for a cell that two fibers hold (item 12). A park needs no rule of its
    own while the frame follows a handle: no other fiber holds it.

11. **A closure writes the contents of a cell it captured** (`Frame.captureContents`, `captureCells`).
    *Withdrawn 2026-12-30 (#3341), its cell half: `captureContents`, `captureCells`, the replay of a callee's moments (C), `storeNamed` and `duringCells`; a closure that writes in place the contents of a cell it captured is refused (`Frame.writesCaptured`), and none can since (B) lends `with`'s function nothing it may write. A capture's record field slots (`captureSlot`) stay: no frame follows a cell (item 14, *What goes*).
    The text records the rule as it was built.*
    A capture whose layout has a handle is followed as a parameter is (`Root.tracked`): the code that
    runs the closure is its caller. Its root is made where the body first names it, which can be inside
    an arm or after an early return; it is joined and noted as a parameter's is, from the start of the
    body: the arms of every `case` and every operand that may not run are joined in a closure's frame
    (`saveCells`, item 6), and each return point before it holds the capture as it was there, its value
    in the renewal (item 3) and the read of its contents (item 7), as does the mark of a call in a hole
    of markup before it (item 12; `backfillCapture`). Before, an arm that stores nothing, a `?` before
    the store and all storing arms but the last walked were dropped from the renewal
    (`run/CellClosureJoinsPathsLive`). So in the closure's own frame a write of a captured cell's contents
    passes §5 test 1, is judged there by tests 2 to 4 against the closure's own holders, and the contract
    publishes it (`W` at the capture's `◆`) with the renewal (item 3); a capture's cells are read where
    the closure answers (item 7). A store into a captured cell lets escape, in the closure's frame, what
    the holder cannot name: a value the closure was handed, or one read through such a value (a callee
    that runs the closure can hand it back and write it: `run/SanitiserCellStaleLength`). The cell's
    own old contents, another capture and a cell the closure made are named to the holder by the
    renewal. The holder judges the closure where it runs it:
    - **a call of the closure** (`apply`): the captures are arguments, as before; each is read at its
      latest version (`capVal`, item 5);
    - **a call that runs it within the call** (`runsWithin`: every use from the closure up to the call
      is a known contract that neither loses it nor is the default, nor answers it or lets it escape:
      a holder that answers a wrapper `λx → f x` of it, or keeps it, runs it where the frame calls the
      wrapper, after the call and any number of times, `keepsFn`; `run/CellClosureWrappedLive`, and
      core's `Random.map`): the code reads there what its contract reads, writes and renews of each
      capture, at the version before the call's renewal (`readBy`, as `apply` reads a direct call's
      arguments): a write of the contents made before the call is judged against that read
      (`run/CellClosureReadsAtRun`); each write of a captured cell's
      contents is a demand at that call on the frame's latest version, judged against the call's other
      arguments (not the one that holds the closure) and the other captures of each closure on the way
      (`Use.inner`); a renewal makes a version (item 5), which also keeps the old contents at each
      location whose renewal does not name them (`renewHandle`'s `maybe`: the callee may run the
      closure no time at all), where its sources name only captures, cells the closure made and
      `outside` (`capturedSrcs`); a cell the closure made is named as its answer names it at the use
      (`answerOfCode`), so one list it stores and answers is one cell (`run/CellClosureWritesLive`'s
      `storeAnswered`). A handle of the capture that another of those operands holds is two
      names of one cell at the call (the apart-arguments rule, §4.4): a write there is refused
      (`disjoint`), and a renewal is one of an argument the frame does not follow (item 5). The
      callee can run the closure again within the call while it holds what an earlier run handed
      it, and the demand is judged once: a write is refused where the closure lets the captured
      contents, or a cell its renewal of them names, reach the code that runs it (its answer, an
      escape, the renewal of a cell it was handed: `handsContents`; the four last programs of
      `run/CellClosureWritesLive`);
      and since the callee can run it more than once, a later run writes in place what an earlier run
      stored in the cell: the write is of each value the renewal names at the written location too,
      after any number of runs (the closure of the renewal, item 12's amendment of 2026-11-26, (a)) (a
      capture's cells, another location of the cell's own contents, and `outside` for outside the
      frame or a value the callee handed; not a cell the closure made in its run,
      `run/CellClosureRunsTwiceLive`); and where that renewal holds one cell at two places of the
      written location (`twice`: a run that pushed a second copy of an element), the later run's
      write is of a cell at two places, refused (`storedAtoms`' answer, also in a writer's run, item
      12). *Amended 2026-11-21:* before §3.4's amendment the renewal named the cell's every part at
      its outer place and the call was refused `disjoint` for that; with each part at its place the
      two runs are told apart only by `twice` (`run/CellContentsAtTheirPlaceLive`'s `twiceArms`).
      *Amended 2026-11-22 (#2598):* the cell the closure made in its run is excepted only where it
      let the cell escape nowhere. One it let escape (its source in the renewal has the escape bit,
      `fresh!`: a `Deferred` it completed, a fiber it spawned, a queue, a callee that keeps it) has
      another holder (§5 test 3), which reads it after the later run writes it in place: the write
      is refused (`escaped`, `Stored.escaped`), at a call that runs the closure within and in a
      writer's run (item 12). Before, `storedAtoms` dropped every `fresh` source without reading the
      bit, and `List.map [ ⊤, ⊤ ] g` with `g` storing `l` and completing a `Deferred` with it pushed
      onto `l` in its second run (`run/CellClosureStoredEscapes` and its live twin). The callee may
      run the closure once only: no rule counts its runs, so that program is refused too. Nor is a
      cell the closure made excepted where its contract names it at another location than the
      written one (`freshElsewhere`): another location of the cell's contents (`Ref.set r ( l, l )`,
      `{ a = l, b = l }`, a callee's `( l, l )`), its answer, a renewal of another cell, a function
      it hands it to; another location of the contents counts where it can hold the same cell (not a
      field slot beside a list, nor a list above or below the written one where neither is wide: a
      row's `fresh` names the new cells of each with one site, `sameCellAt`). The later run's write of
      one location is of the cell the other holds, refused
      (`disjoint`); before, the first run's `( l, l )` and the second run's push onto its first part
      changed the second (the lane's reviewer, five programs). The same holds of an old cell of the
      capture: where the written location holds it after the call (its renewal names it, or keeps its
      own) and another location holds it too, its renewal naming it or, with no renewal, keeping its
      own (`Ref.update r λ( a, b ) → ( a, a )`, `( b, b )`, `{ o \| b = o.a }`, `( a, [ a ] )`), the
      later run's write of it is of the cell the other location holds, refused (`disjoint`,
      `namesOld`, with the same `sameCellAt`: a renewal of a dictionary that names its values' old
      cells names them as a summary does; the reviewer's second and third rounds, eleven programs);
      and the first run's write of a location is of the cell another location of the contents
      holds now, where the two name one cell whatever its names there, refused (`disjoint`,
      `heldAtOther`, `StartCells`; item 12's amendment of 2026-11-27, (e));
    - **any other holder** (the default, a lost use, a function parameter of the frame, a list, a
      spawned fiber): the closure runs at times the frame does not see. Each handle it captured is
      shared (item 8), and a write of a captured cell's contents is refused (`call`).
    A closure is no holder of its captures until it runs: a handle it captured is not shared where it is
    made, so the frame keeps writing the contents in place until the closure goes where the walk does not
    follow it. `run/CellClosureWrites` and its live twin `run/CellClosureWritesLive`;
    `run/SanitiserCellReentryApart`, `SanitiserScopeHost` and `SanitiserNestedCallbackWrite` are
    accepted and run in place.
    *Amended 2026-12-07 (#2569).* **A store of a new name.** What a store into a captured cell names
    to the holder is also a name of a root the frame made whose location holds only such cells
    (`Frame.storeNamed`): a new name (`version`, §5.1) of the capture's own contents, which a callee
    wrote in place and answered, or an alias of them. `Ref.set r (List.push (Ref.get r) x)` stores
    the contents it wrote, the same cell, and the renewal names it as the capture's own (`π◆ :=
    π@1`), as a parameter's renewal does (`push1 r = Ref.set r (List.push (Ref.get r) 1)` publishes
    `π1◆ W π1◆ := π1@1`). Before, only the capture, another capture, a fresh root and a cell the
    code made in its own storage (`own`) were named, so the version escaped at the store and the code
    was refused wherever it ran (`handsContents` at a call that runs it within, `escaped` at a direct
    call), though `Ref.update r λl → List.push l x` was accepted. A location that also holds a cell
    the code was handed, a derived or taken storage, or a run the walk follows no further
    (`caps_depth_max`, the budget) is not named, and escapes as before. `run/CellStoreWritten` and its
    live twin `run/CellStoreWrittenLive` (a loan read after the runs, a stored list the function also
    answers, a list stored in a second cell).
    *Amended 2026-12-14 (#3001): every version a call can show a function it runs within.* **At a
    call whose callee renews a cell the frame follows, a function the call runs within it reads the
    cell through its own capture at every version the call can show it: as it is before the call,
    as the renewal leaves it, and as the callee holds it at a switch point of its own
    (`Src.parked`). So while the call's operands flow (what a function stores in a cell, lets
    escape, hands to another function or to its own parameter, answers), each such cell's latest is
    a version during the call that holds, at each location, what the cell holds now and every
    source of the renewal there, held or parked (`duringCells`; read as `renewHandleOf` reads them,
    with the call's key, so a cell the callee made is the root the version after the call names);
    once they have flowed, before the call's marks, writes and renewals, the cell gets back the
    latest it had (`duringEnd`); and until the call has read its answer it reads as the join of the
    version after the call and the version during it (`duringAfter`). A cell the call does not
    follow (shared, or a share noted for it) gets no version during the call: what the callee
    stores there escapes (item 5).** The callee can renew the cell only through an operand that holds
    the handle, and the function reads the new contents through its own capture. The bullet *a call
    that runs it within the call* above read the capture at the version before the call only, and
    the call's answer at the version after it only; item 12's amendment of 2026-11-26 (#2698) made
    the first sound for a write of the capture (the second name of the handle refuses it,
    `disjoint`), not for a read that outlasts the run: `g c k = (Ref.set c [ 5, 5 ]; k ⊤)` called
    as `g a λ⊤ → Ref.set b (Ref.get a)` named `b`'s new contents as `a`'s old ones, the version
    after the call named `[ 5, 5 ]` as the frame's alone, and `Ref.update a λxs → List.push xs
    8` was accepted while `b` held the list (in place `5,5,8`, copying `5,5`; blind rounds IC and
    HU: the renewal by `Ref.set`, `Ref.update` or `Ref.modify` storing a copy, a swap of a pair's
    parts, a nested callee, a wrapper, the caller's own list stored, a list the callee made, stored
    and answered; the closure run directly, by `List.map`, `Maybe.map`, `Task.scope`, `Log.span`,
    a lambda applied at once or after a yield; what it read stored in a cell, a `Dict`, a record, a
    nested list or a cell of a cell, sent to a `Deferred` or a `Queue`, or answered to the callee,
    which answered it; through a partial application, a handle in a record field, a closure bound
    to a name, a local closure, and the whole shape in one frame; and, found by the fix's
    adversarial reviewer, what the closure stored in a cell the callee handed it, answered to the
    callee which handed it to another function or a partial application, or handed to a function
    the callee gave it). And `x = k ⊤` before the store, answered, read the cell at the version
    after the call only, so a loan of the old contents was written in place while the callee's
    answer was that list. A first version of the fix judged the function again after the renewals,
    on what it stores in its captures, lets escape and answers; the reviewer's five routes through
    its own parameter and through other functions got past it, so the cell is read during the call
    wherever a capture is read. It came in with this item (b7b23c6ba5, 2026-11-20): before, a
    closure that captured a handle shared it where it went to a holder. It is the pessimistic side:
    no contract orders a renewal and the run of a function, so a function the callee runs before
    it renews the cell is read on the renewed contents too, and the caller's later write of them
    in place is refused where the other holder is read after it (the run-then-renew programs of
    IC's grid; the reviewer's "emit, then clear the buffer" and "snapshot, then commit", #3002);
    and where what the function kept escapes, the renewed contents escape with the old ones.
    `run/CellClosureReadsRenewed` and its live twin, `browser/inline/CellClosureReadsRenewed` and
    its live twin.
    *Superseded 2026-12-16 (#3005) by the amendment below, as are the parts of item 12 it names.*

    *Amended 2026-12-16 (#3005): a callee's cells are one ordered summary, replayed by its caller.*
    **This amendment replaces what a caller learns about a cell a callee holds while the call runs:
    item 11's amendment of 2026-12-14 (#3001, the version during the call), and in item 12 the
    two-version pass of the amendment of 2026-11-26 (#2698, `within_renews`), the amendments of
    2026-11-21 (#2592, `flag_p`), 2026-12-12 (#2967, the share an earlier run made), 2026-12-13
    (#2976, #2977, #2989: `flag_p` before the park, `flag_q`), 2026-12-14 (#2992, #2995, #2996:
    `Src.parked`).** Each of those described a call by two pictures of each cell, at entry and at
    exit, and a side fact for one order of events between them; each of the six holes of
    2026-12-13 to 2026-12-14 was an order of events that no side fact named. Now a contract says,
    for each handle of a parameter or a capture, what the cell holds at each point where code of
    the caller can run inside the call, and what the call writes before and after that point; the
    caller plays the call through those points against its own holders. A new order of events is a
    different summary, never a new flag. Item 10, item 11's bullets on a direct call and on *any
    other holder*, the apart-arguments rule (`disjoint`), the writers' and readers' conditions
    (`registerWriter`), their fixed point (item 12 (a), (b), (e)), the probe, the mark
    (`flag_m`), *Marks reach the frame*, *Revocation* and *A defect* are unchanged; so are the
    renewal (item 3, the cell where the call returns) and the paths (item 13).

    (A) **The events.** The walk of a body sees, for each handle `h` of a tracked parameter or
    capture (item 4), these events, each at a time of the walk (`timeOf`) and in a context (§6
    rule 7):
    - **store** (`S`): a call renews the cell (item 3); from then on each location of the contents
      holds the store's sources;
    - **write** (`W`): a demand (§5) writes in place what a location of any parameter or capture
      holds, or a cell the body made; it is an event of every handle, since a cell of the caller
      can hold the written value unknown to the body (#2977);
    - **park** (`P`): a switch point (*A switch point*, item 12, a call in a hole of markup among
      them): another fiber, a sink or a callback can run there, read the cell, keep what it read,
      write its contents in place where it is a writer, and store into it; a cancel of the run
      ends it there, and code that runs after the cancel reads the cell as it is there (C at P
      is P, item 12's amendment of 2026-12-13);
    - **run** (`R k`): the function at parameter location `k` (a function parameter, or a function
      held in a parameter location, `Contract.held`) runs within the call (a call of it, a holder
      the walk follows that runs it within, `runsWithin`); it reads the cells it captured as they
      are there, and can store into them and write them;
    - **fork** (`F k`): the function at `k` goes to a holder that starts it in a fiber of its own
      (`Fn.forks`): from then on it can run at every park;
    - **end** (`E`): a return point (`?`, the end): the renewal (item 3) and item 7.
    An escape, an answer, a hand-on to a function and a read are no events of their own: each
    names what it reads of the cell by a source (`param` of a location below `h`: the body read
    the cell and named the value as its entry contents, since it cannot see a store by code it
    ran), and the caller resolves that source against what the cell can hold by then (D). They
    keep their flags and sources as before.

    (B) **The summary: one moment per kind of point** (`Contract.moments`). For each handle `h`
    of a parameter location, and each kind of point `κ` (`park`; `run k` for each function
    location `k` of the contract; `fork k`), the contract holds at most one **moment**, the join
    over every event of that kind on every way of the body of:
    - `held`: per location `ℓ` of the cell's contents, the sources the cell holds there at the
      event, read as `publishRenew` reads a return point (`expandSrcs`' inverse, `atomSrcsIn`); a
      location the body did not store since the entry holds its own `param` source;
    - `stale`: per location, the held sources that a write before the event, in a context that
      can be on a way to it, wrote in place after the cell took them under the name it holds them
      by (`writtenStale`: the root's own name is from the entry, a version's from where the store
      made it, `Root.named_at`) — the cell holds the written value under its old name there;
    - `renamed`: per location, the held sources that such a write wrote and that the cell holds
      under a name given after the write (a store of the written value): the new value, (F) 1;
    - `wrote`: the parameter locations that such a write before the event reaches (`markAtoms`):
      the cell's own old contents, a caller's value the body cannot see, can be one of them;
    - `after`: the held sources that a write after the event, in a context that can be on a way
      from it, writes in place;
    - `pre`: the kinds of the events before it in a context that can be on a way to it (a bit
      set; a kind in its own `pre` can come after itself: the run of a function a holder runs
      more than once, a park in a loop).
    **And one park of no handle** (`h` none, no `held`, `after` or `wrote`), wherever a park
    can come after a run or a fork, with that `pre`: a function the caller hands can capture a
    cell of the caller that no parameter of the body names, and a writer or a reader of the
    caller that runs at that park reads what the function stored there, or is the function the
    body forked (`runSleep s = (s ⊤; Task.sleep 5 ms)`, `spawnSleep w = (Task.spawn w;
    Task.sleep 5 ms)`, #2698). The caller plays it as a park of every cell it follows ((C) 3),
    each at what (1) reads of it. A worded row whose words start a function in a fiber of its
    own (`Fn.forks`) has that park after the fork.
    The end has no moment: it is the renewal, and item 7 reads a stale value there. A location
    with no moment of a kind has no such event. A worded row has no other moment: its
    words name no point inside the row where code of the caller runs but the function a cell's row
    runs on the contents, which the words hand it `free` (item 2) and the apart-arguments rule
    judges, as before; the row's own switch point is the caller's, at the call (*A switch point*),
    and its words state no write in place of a value it stored (`Check.cellRow`, `wordedFn`).
    *Amended 2026-12-25 (#3172):* so a worded body whose walk has a moment or a mark of its own
    that the words do not state is refused where it is declared (§6 rule 10, *Below*, *the points
    inside the call*); before, a row that read its cell, slept and read what it had read was
    accepted, and a writer fiber of the caller wrote that value in place at the sleep.
    *Amended again 2026-12-25 (#3174):* so is a body that also reaches JavaScript, by the marks and
    moments of its own part (§6 rule 10, *What a worded body that reaches JavaScript does itself*).
    A switch point at a call of a callee that JavaScript can run past its words is the callee's for
    what the call does with what it is handed; a value of the body's own kept across it is not.

    **The fold.** An arm's events join with its siblings' by kind (§6 rule 7); a part that may not
    run is an arm (item 6). A body has no loop: a loop is a call. A call in the body plays its
    callee's moments (C) into the body's own: a moment of the callee on a handle that is the
    body's own parameter's or capture's handle is an event of the body's own kind at the call
    (`run j` of the callee's function parameter that the body hands its own `k` is `run k`, a park
    is a park, `fork j` is `fork k`), with the state the play left there and the writes the play made before it ((C) 7); a callee that runs a
    function more than once (a fold's callback; any holder not known to run it once, `runsOnce`)
    is one whose moment has its own kind in `pre`, and the body plays it to the fixed point (C,
    (5)). A recursive group's rounds start from no moments and join each round's with the last
    (`Contract.join`): every field is a set over finite sets (the contract's sources, which are
    finite, §4.2; its locations; its kinds), the join is their union, so the rounds rise to a
    fixed point and stop. **The bound:** a handle has at most `2·F + 1` moments, `F` the count of
    function locations of the contract, and a contract one park of no handle; a moment's `held`, `stale` and `after` are subsets of the
    sources of the contents' locations, `wrote` of the contract's locations, `pre` of the kinds.
    No count of events, arms or rounds makes it larger. Each moment noted, each source compared
    and each moment played is work (§8): past the budget the walk gives up and publishes no
    contract.

    (C) **The replay.** At a call that is a switch point, after the call's own switch point (as
    before) and before its writes, marks and renewals, the caller plays the callee's moments
    against what holds each argument's handles at the call. Each play has a **time of its own**
    (`timeOf` after `entered` moves, as `parkedRuns` made one), later than the call's switch point
    and every earlier play, and earlier than the call's writes of (6):
    1. **What a cell holds there.** A moment's `held` source that names a location below any
       handle of any argument (the callee's own read of entry contents, of this cell or another
       one) reads that cell as it is at the call, `V0`, joined with what every play before this
       one in the order of (5) left in it: a function of the caller that a run played (its
       renewal of its capture, item 3, closed over its runs, item 12 (a), with `maybe`) and the
       caller's writers and readers at a park played. Every other source is read as the call's
       result sources are (`expandSrcs`, with the call's key, so a cell the callee made is the
       root the version after the call names, and one cell named at two moments is one root).
       That is the cell's **state** at the moment.
    2. **Writes before the moment.** The atoms of each `stale` source of the state, and the atoms
       the call's arguments hold at each `wrote` location (not only those the state holds: the
       arguments' cells can be one the caller cannot tell apart from it), but those a `renamed`
       source of the state holds, were written in place before the moment: a read of one of them
       there, by a writer, a reader or the function a run plays, is a read of the written value
       (§5 test 4), and refuses the call, with the `List.copy` fix. They are the frame's own writes
       before the event the play makes, for its own moments (7); (F) 2 says why they are no
       demands of the call.
    3. **A park.** Every followed handle of every argument (`Root.tracked`, not shared, no share
       noted, no second name at the call; a second name is item 11's: another operand that holds
       the handle and writes or renews the contents, or a closure on the way that does, not a
       closure that only reads its capture) gets its state at the park as its latest, all at
       once; then every writer and reader that can run there runs, to the fixed point (item 12
       (b)): one made before the call, and one made in the call where a `fork k` is in the
       park's `pre`. What a reader or a writer reads there of a value written in (2) is a later
       read of the write (§5 test 4): refused, with the `List.copy` fix. Where a handle is not
       followed (shared on any way, no tracked root whole, a second name of it at the call, a
       handle no frame follows: item 4), every holder of it can run there: each atom of its state
       escapes at the park's time (`noteEscape`, item 8), and where the state holds a `stale`
       source or one of `after`, the call is refused: another holder can read the value that the
       callee wrote, or will write, in place (the diagnostic of `parkedHeld`). This is judged in
       every frame, one that follows no cell among them (#2996).
    4. **A run.** Where the caller knows the function at `k` (a closure, a known code, a function
       the frame made), each cell it captured that the frame follows has, while the function is
       judged (what it reads, writes, stores, lets escape, hands on and answers, item 11's bullet
       *a call that runs it within*), the state at the `run k` moment as its latest, at the play's
       time: what it writes is a demand at that time, before every later play; its own moments
       are played there in turn, nested, each at a time of its own; and its renewal of a capture
       is what a later play reads (1). A callee's answer source `answer k` is read with the cells
       at the `run k` state (§6 rule 2).
    5. **A fork.** A function at `k` with a `fork k` moment is registered as before (a writer, a
       reader, or a share); it runs at each park whose `pre` holds `fork k`, and at the caller's
       own switch points after the call.
    6. **Order and fixed point.** The moments are played in an order that keeps `pre` where it
       has no cycle; a set of moments that are each in the other's `pre`, or a moment in its own,
       is played as a sequence repeated until every one of them has been played after every
       moment of its `pre` and no play adds an atom to a state, a share or a demand (a write in
       place changes no state, so it is the demands that are compared). A share a play made is a
       holder at every later play: a run that offers the handle to a queue before a later run
       stores, parks and writes there is refused at the later run's park (#2967).
    7. **The frame's own parameter or capture.** Where a handle of an argument is the caller's
       own parameter's or capture's (a wrapper, a second level, a method, `where` evidence, a
       closure), each play is also an event of the caller of the same kind (a park is a park;
       `run j` of a callee's function parameter that the caller hands its own function location
       `k` is `run k`, `fork j` is `fork k`; a run of a function the caller knows is no event of
       its own, but its nested plays are), at the play's time, after the writes of (2). The
       caller's own moment is then made from its own walk as for any event (B): its `stale` and
       `wrote` see (2)'s writes, which are before the event, its `after` sees (8)'s writes, which
       are after it, and its `pre` sees the plays before. So a wrapper publishes what its callee
       publishes, read through its arguments.
    8. **After the moments.** The cell holds, where the call renews it, the renewal (item 5), and
       at every other location what the plays left there (#2989's reviewer: a writer's run at the
       park stays). The call's writes, escapes and marks are then made as before, at the call's
       time, after every play: a write in `after` is so judged after what ran at the park. They
       include, at that time, a write of the atoms that each played moment's `after` sources hold in
       its state: the callee can write there a cell it made, which no flag of an argument names,
       and a frame that plays the moment for its own caller ((7)) must see that write after its
       event. A
       `param` source of a location below a handle in the call's result, in what it hands a
       function, in another cell's renewal and in the flags of locations below a handle reads the
       cell as (1) reads it after every play.
    A function value whose moments a holder cannot play (it goes where the walk does not follow it:
    *any other holder*) and that has, on a handle of its capture or its parameter, a park whose
    `stale` or `after` is not empty, is refused there, as the handle has another holder (3)
    (`storesParked`, `paramsParked`, read off the moments). And what such a function holds in a cell of
    its parameter or capture at a park, other than the cell's own old contents at their own
    location, is a source of what it stores there for its holder (`flowRenews`, `flowStored`):
    every holder of the handle can read it at the park and keep it (#2992's programs through a
    function value: `apply stash r l` with `apply f r l = f r l`; found by the evidence run of
    `hq-spr`, accepted by the first build of this amendment). **What the body stored at a switch
    point** (item 12's bullet of that name): its escape where an operand of the switching call can
    read the contents (the probe's operands) stays, and so does the mark (`flag_m`) on a handle
    that holds there a value that is not its own old contents at their own location (`storedAt`,
    #2600); every other part of that bullet and of its amendments (`noteParked`, `flag_p`, the
    parked sources) is replaced by the park moment. A recursive group's verdicts are those of its
    last round, as for every other fact (§6 rule 9): a round that started from fewer moments
    judges nothing that stays.

    (D) **Why these events and no others.** Only code of the caller that runs inside the call can
    see a cell between the call's entry and its exit: a fiber, a sink or a callback at a park, a
    function the call runs, a fiber the call forks. Each kind of point is one kind of such code;
    the state at it is what that code can read; `stale` and `wrote` are the writes it can read
    after (a later read, test 4), and `after` the writes it can see happen to what it took (an
    escape before a write, test 3). The callee's own reads, escapes, answers and hand-ons see the
    cell only through what it read, and a read after a run or a park is resolved by (1) against
    every store that code can make. The end is the renewal. A cancel is a park (A). The six holes
    in these terms: #2977 and #2989 are a write before a park, read there (`wrote`, `stale`);
    #2992 and #2995 a store before a park and another store after it (the park's `held`, never
    the renewal); #2996 a park on a handle no frame follows (2); #3001 a store before a run (the
    run's `held`); #2967 a share by an earlier run (5). And #3002's programs, a run before a
    store (`flush c emit = (emit ⊤; Ref.set c [])`, `commit c snap new = (snap ⊤; Ref.set c
    new)`): the run's `held` is the cell's own, and the caller's later write of what the store put
    there is no write of what the function read. That holds for one call: where the call is itself
    run more than once (in a fold, in a recursion), the run comes after the store of an earlier
    run, its `held` names the store's cell, and every list that site makes is one name (§4.2), so
    the caller's later write of the cell's contents is refused where what the function kept is read
    after (the pessimistic side, #3002). **The fold loses order, never an event:** one park moment
    stands for every park, so a fork in `pre` is judged against what the cell holds at every park,
    also one before the fork (`Ref.set c x; …; Ref.set c []; Task.spawn w; Task.yieldNow ⊤` judges
    `w` on `x` too); a judgment at a moment reads a superset of what each event holds, and a
    refusal it reaches is one of the events or of the pessimistic side.

    (E) **The block.** A contract has `moments` (per handle location, per kind: `held`, `stale`,
    `after` as source lists, `wrote` and `pre` as sorted index lists); `Src` has no `parked`;
    `flag_p` (64) and `flag_q` (256) are no flags, and their bits are not given to another flag
    in this block version. A block is version 9 (§7.1): a block of version 8 is a miss. The dump
    writes, after a handle's flags, `‖κ@k loc: src …` for each moment: `~` before a stale source,
    `!loc:` for an `after` one, `wroteN` and `preN` for the indices; a park of no handle is `‖park
    pre…` after the first parameter.

    (F) **As built** (`Contract.Moment`, `Frame.noteEvent`, `publishMoments`, `playParks`,
    `playRunBegin`, `playRunEnd`, `readsWritten`). Six points the code settles that the text above
    left open, each on the pessimistic side or with no verdict of its own:
    1. **A source the cell holds under a name given after a write** (`Held.renamed`): the body wrote
       the cell in place and stored the written value back (`Ref.update c λl → List.push l 1`), so
       what a fiber reads there is the new value, which a copying run reads too. A `wrote` location
       that such a source holds is not a write before the moment for that source ((C) 2). Without
       it, `updateSleep c = (Ref.update c push; Io.sleep 20)` called beside a reader fiber was
       refused, which the old mechanism accepted (`run/CellCalleeWritesBeforePark`'s `updated`).
       The exemption is of one cell and of this play only (`wroteBefore`): an atom a cell holds
       renamed is still written for another cell that holds it as it was, and the frame's own
       moments see every write before the event, since a caller of the frame can hold the written
       value in a cell the frame cannot tell apart from it. The code review of #3005 found both:
       `g c1 c2 y = (y2 = List.push y 5; Ref.set c1 y2; Io.sleep 20; Ref.set c2 [ 0 ])` with `c2`
       holding the caller's `y` beside a reader fiber, directly and through a wrapper, printed
       `1,2,5` in place where copying prints `1,2`. A frame whose own parameter's or capture's cell a play holds
       renamed holds it renamed in its own moment too (`PlayWrite.renamed_of`, `renamedMark`): a
       wrapper of `Ref.update c push` twice, whose caller has a reader fiber, was refused through
       the wrapper and not directly (five programs of the code review's generator).
    2. **The writes before a moment are judged where they are read, not as demands of the call.**
       A play takes the atoms of its `stale` sources and of the arguments at its `wrote` locations
       (less the renamed ones, 1), and every read that a writer, a reader or a run's function makes
       at the moment that reaches one of them refuses the call (`readsWritten`, `later_use`). The
       atoms are kept as the frame's own writes before the moment for its own moments ((C) 7,
       `play_writes`), not as demands: a demand there was also judged against reads of the call's
       other parts and of the frame's renewal at the same point, which the callee had judged, and
       refused safe programs (the dead twins of `run/CellStoreWritten`, `CellWrittenInOperand`).
       The `after` writes are demands of the call at its writes ((C) 8), and the renewal names a
       cell they reach anew (`renew_after`, as a written location the callee answers, `oldNames`).
       They are made only where code of the caller could have taken the value at the moment
       (`Play.ran`): a function a run plays that holds the handle, or a writer or a reader at a
       park that read one of the atoms. Otherwise only the cell holds it, the renewal names the
       written value, and a demand there was judged against the call's own answer
       (`collect c = (Ref.set c [ 0 ]; Io.sleep 5; Ref.update c push; Ref.get c)`, refused until the
       code review of #3005, which the old mechanism accepted).
    3. **What a supply asks after a moment is no write of it**: a demand of kind `supply` (a
       function the body hands a location may write it) after the moment is judged by the body's
       caller where that function flows (`Fn.free`), so no `after` counts it; before the moment it
       is a write like any other (`stale`, `wrote`): `applyPark f c x = (x2 = f x; Io.sleep 20;
       Ref.set c x2)` with `f` pushing onto `x` wrote `x` before the park.
    4. **A play that shows nothing new is not made**: a park or a run whose cell holds only its own
       old contents at their own locations, unwritten, with no `wrote`, no `after` and no fork
       before it, is the call's own switch point again (`parkNews`), and a park of no handle is
       played only where the frame has a writer or a reader, or a parameter or a capture of its own
       a caller can follow. **A play takes no time of its own**: what it reads and writes is the
       call's, at the call's time, which every judgment of the frame already reads as one point; the
       order inside the call is the moments' (`readsWritten`, the plays' order), and the frame's own
       events and the plays' marks of one time are ordered by their sequence (`Event.seq`,
       `PlayWrite.seq`): the call's own switch point comes before what its plays wrote, and a
       fork a play makes before the park it plays.
       Its state names each cell as it is there and makes no name old (`SrcState.keep_names`).
    5. **A handle of the frame's own parameter or capture that the frame does not follow** at a
       park whose value is written before or after it: the frame's own contract gets, on that
       handle, a park whose `after` is `outside` (`parks_own`), which every caller reads as
       (C) 3's refusal unless it follows the cell, as the old `flag_p` read.
    6. **What the cell holds after the plays** is what the last play left there (a writer's run
       at a park renames what it wrote), not the join of every play's value: the join is what a
       source of the cell's own contents reads ((C) 1, 8), and a later read of the cell through it
       read the written list under its old name (`Lib.act c x = (x2 = List.push x 5; Io.sleep 20)`
       beside a writer fiber of another cell, blind round GZ's `ford` dead twins, through a
       wrapper, a method and a local function). A play's state that holds only the cell's own
       contents is a rename, no renewal of the frame's parameter (`rename_of`, `onlyRenamed`).
    7. **A writer or a reader made in the call** runs, after the call, on the cells as the call
       leaves them (`runEnd`): the park after the fork that a worded row such as `Task.spawn`
       names no moment for. The pass of the old mechanism on the version before the call is gone:
       a walked callee's parks after the fork are its moments.

    *The cost:* 1 300 lines of the old mechanism's functions went (`duringCells`, `duringAfter`,
    `parkedAtCall`, `parkedOf`, `parkedRuns`, `parkedAfter`, `finishParkedAfter`, `entryHeld`,
    `writtenStale`, `renewedAfter`, `renamedFrom`, `noteParked`, `notePark`, `parkedIn`,
    `parkSrcs`, `parkedWrite`, `parkedBefore`, `anyParkedWrite`, `expandHeld`), with `flag_p`,
    `flag_q`, `Src.parked`, `within_renews` and `Demand.parks`.

    *Amended 2026-12-17 (#3006, #3007, #3008, #3009, #3010): a play loses no event of the frame's own.*
    Four blind findings on the first build of this amendment, and one that the fix's own sweep
    found, were each a place where a play decided that an event or a write was not the frame's, and
    dropped it:
    - **(F) 4, the park of no handle.** "A parameter or a capture of its own a caller can follow"
      was read as a cell parameter or capture, so a frame whose parameters are functions (a wrapper
      `f k = g k`, a second level, a local wrapper, a wrapper in another module) did not play its
      callee's late park and published none: its caller's writer never ran on what its function
      stored before the park (#3006). A function parameter or capture is one a caller follows: the
      caller hands a function that captures its cells. So a park of no handle is played in every
      frame; it is an event of the frame's own (C 7), and costs nothing where no writer or reader
      runs and the frame publishes no moment.
    - **(C) 4, a function the frame knows, run within a call.** Its moments are played where a
      call runs it within also when it writes and renews no capture (a closure `λ⊤ → (a = k ⊤;
      Io.sleep 5; a)` that only runs the frame's `k` and parks), and in order, as at a call: its
      parks before a run, then each function it captured, flowed where it runs them at the state
      of the cells at its `run` moment (its runs of the frame's own functions are the frame's
      events, a fork of one is registered), then its parks after a run (`captureCells`; before,
      the captured functions flowed only after its renewal, so the frame's own `run k` came after
      the park it preceded). And what such a function reads of a capture it only reads is a read
      at that state (`readBy`): a callee that wrote in place a list it made and stored, then runs
      the caller's `k`, then stores something else, had `k`'s read of the stale list judged by no
      one, since the renewal no longer names it (#3007).
    - **(F) 2, `Play.ran`.** A run of code the frame does not see (its own function parameter or
      capture, a function held below one, unknown code) is one where code of the caller could
      take the value: the frame's own moment is its caller's play of that code (C 7), so its
      `after` writes count (#3008: a closure that a holder runs, which runs the frame's `k` and
      then writes the cell in place, published a `run k` moment with no `after`). The renamed
      hold of a run play is noted for the frame's own event only where that run is such code; a
      function the frame knows makes no event of its own, and the plays nested in it mark their
      own, so a nested park after a write by that function is no longer published renamed (code
      reader CR48's U2).
    - **(C) 6, a function run more than once** (`runsOnce` false: a fold's callback, `List.map`'s
      function): what one run writes comes after an earlier run's parks and before a later run's.
      Where such a function has a park, its writes are noted for the frame's own moments both
      after and before a park of the frame's own at the use, and the frame's writers and readers
      run there and are judged on them (the earlier code reader's `capw/b`: a closure whose first
      run stores a list in the cell and parks, and whose second run writes the list in place).
    - **(C) 3, what the callee holds across a park** (#3010; accepted at f08539ac7a too). A callee
      that runs the caller's `k`, keeps its answer across a park and reads it after
      (`len k = (a = k ⊤; Io.sleep 5; List.length a)`, or `List.concat` of a list of answers)
      reads, in place, what a writer of the caller wrote there at the park, when `k` had stored
      the answer in the caller's cell: the caller saw the run and the park, but not that the answer
      was still held. So a park of no handle now names, as its `after`, the answer of each of the
      body's own functions run before it that the body reads, keeps or lets escape after it (an
      `answer` source of the parameter, a `held` one of a location: `lastAnswerRead`: a read or
      an escape after the park whose value holds the answer, through each entry of a local that names
      it, a view or an element of it, and not through a local's own fresh storage: a list or a number
      computed from it is none); a wrapper that plays
      such a park on a function of its own names it on its own park (C 7, `ans_held`). Where the
      caller's writers run at a played park, a write in place of an atom that such an answer holds
      is a later use's write, refused (`answersWritten`). An answer the body drops, reads only
      before the park, or maps to a fresh list is named by none (the reviewer's dead twins: `_ = k ⊤;
      Io.sleep 5`, `List.map a inc` before the park). The dump
      writes it after `‖park` as `!loc: answer…`; the block's fields are unchanged (version 9: a
      park of no handle's `after` held nothing before).
    **The bound** (B) is unchanged. Its *work* is now what it says: the kinds before an event are
    read off the events before it, one comparison per pair of events (`publishMoments`), charged
    to the budget; before, each event compared every kind against every event, cubic in the count
    of function parameters a body runs, uncharged (600 run function parameters took 27 s; #3009).

    *Amended 2026-12-17 (#3014): a function that answers or runs the frame's own is the frame's own
    to name.* (C) 3's `ans_held` read "a function of its own" as the frame's own function parameter
    or capture itself, or a function held below one, as `Play.ran` did. A wrapper that handed its
    callee a lambda over its own `k` (`f k = g (λ⊤ → k ⊤)`), a local one (`h = λu → k u`), a
    partial (`k _`), a nested lambda, one in a record field, a `Just` or a tuple, one a callee made
    (`wrapFn k = λ⊤ → k ⊤`), or one that answers `k`'s answer in a `case`, a record or a tuple, at a
    second level, in a recursive group or to a callee of another module, published no `after` on
    its own park: the callee kept the answer across its park, and the caller's writer there wrote
    it in place, unjudged (code reader CR49). Whether a function value is the frame's own, answers
    what one answers, or runs one is now one question (`ownFnsOf`), with three readings:
    - `.is`: the value itself is the frame's own function parameter or capture, or a function held
      below one (and `outside` is unknown code);
    - `.answer`: the frame's own functions whose answer the value's answer can hold. A known code
      (a lambda, a local function, a partial, a lambda a callee answered) is followed through the
      sources of its result (`res`), as the caller's `answerOf` reads them: an `answer` or a `held`
      source of a capture names what that capture is or answers, and a `param` source of a capture
      names each function of the frame's own whose answer the captured value holds
      (`holdsAnswer`: `a = k ⊤; λ⊤ → a`);
    - `.runs`: the frame's own functions a run of the value can run: each function a known code
      captured, and each held below a capture, followed in turn.
    A value the walk does not know (`outside`, a function read out of a cell or answered by a
    function), and a source of a known code that its holder hands it where that holder is another
    known code of the walk (`h = λxs → xs; λ⊤ → h (k ⊤)`: `h` answers what the lambda hands it),
    can be any of them: where `.answer` is asked of it, the park names every function `.runs`
    reaches from the value handed and each that went where no rule follows it (`lost`). A result
    source `outside` holds no cell of a parameter or a capture: it names the `lost` functions
    only, which unknown code can have run (`λ⊤ → (_ = k ⊤; top)` names none). A walk cut short, past
    a depth of 8 known codes or past the budget, names every function of the frame's own: the value
    is known code that can reach any of them (a chain of ten local lambdas). Each site asks one reading: (C) 3's park names the answers `.answer`
    gives (`noteAnsHeld`); `Play.ran` asks `.runs`, since a run of code that runs the frame's own
    function is one where code of the caller can keep the value (the pessimistic side); the
    renamed hold of (F) 2 asks `.is`, since a known code makes no event of its own and its nested
    plays mark their own (C 7). The other sites that tell a function value apart (a call's callee,
    `flow`, `mention`, `answerOf`, `knownFns`, `madesOf`) take a known code first and follow it by
    its contract, so they ask no such question. One more site hands a function to code the walk does not follow:
    a call of the frame's own `where` evidence (`v.holdM (λ⊤ → k ⊤)`), which the walk reads as code
    that only reads its operands. Each function of the frame's own that a run of an operand can run
    (`.runs`) goes where no rule follows it (`lost`, `loseRun`), as the function itself does when it is
    the operand (blind round II).

    *Amended 2026-12-17 (#3009, reopened):* a park's `after` read each run kind of its `pre` by
    scanning every draft and every parameter (`flagIndex`); a body whose every run of a function
    parameter is a park was quartic in their count (600 runs: 16 s on a safe build). The draft and
    the parameter at each flag location are now read off one table made once per body. And the
    moments a body publishes are charged to the budget by their sources and kinds, as they are made
    and where they are joined (`normalMoments`): a body of 220 cell and 220 function parameters, each
    run, parked and stored, took 11 s of a safe build to reach the budget (blind round IJ).

    *Amended 2026-12-17 (#3015): a store-back inside the call is before the call's own writes.* A
    write in place stored back keeps one array: the new name the store gives (a version whose run
    holds the old name, `dead` at the store's time) is the old array with every write made up to
    that time. So a write of the old name **at or before** the store's time is one the new name
    holds as written, and a later read of the new name is no read of a stale value (`isOld`); a
    write of the old name **after** the store's time is a write of the array the new name holds,
    and a later read of the new name reads it (§5 test 4). The rule is one of program order: the
    death of a name must be earlier than every write that comes after the store in the program.
    (F) 4 made a play take no time of its own, so a writer's run at a played park, and a function
    a run played, that wrote the cell's contents in place and stored them back, killed the old name
    at the call's own time, and (C) 8's writes of the call, which come after every play, were judged
    at that same time: the callee's write of the contents it read at the park (`W π1`, an `after`
    source, resolved to the cell as the play's state named it) was read as a write that the
    writer's store had already taken in, and the caller's later read of the stored value was judged
    against nothing. In place the callee pushed onto the array the writer had stored; copying, it
    pushed onto a copy (`g c = List.length (List.push (Ref.get c) 4)` beside a writer fiber `Ref.update
    ce λl → List.push l 3`: `1 0,4,3` in place, `1 0,3` copying; blind round IH and its 19 variants).

    Now, wherever a call played a moment (a park on a cell the frame follows, or one where the
    frame's writers and readers ran: `Play.any`; a run: `Play.cells`), its own writes (and (C) 8's
    `after` writes) are judged for old names at a time one past the call's (`afterPlays`,
    `Demand.old_at`), its renewal and its answer name what they hold at that time (`holdTime`; an answer names a
    written value it hands back anew, `oldNames`), which no other
    record takes (the clock skips it, `Frame.reserved`). A store-back of the plays, at the call's
    time, is then before the writes, and the later read of its new name reaches the callee's write
    of the old one; the call's renewal, at the later time, still takes in what the callee wrote
    before it stored. Every other judgment keeps the call's time: the reads after a write (`u.at >
    d.at`, so the call's own reads of its arguments are no later reads of what a play wrote), and the
    frame's own moments, which order the writes inside the call by the plays' marks ((C) 2, 7). A
    first build moved the call's writes, reads and marks all to the later time: it refused a safe
    callback of `Maybe.andThen` that writes its argument (the call's read of the argument came after
    the run's write) and a wrapper whose callee writes before running `k` (its write became an
    `after` of the wrapper's `run k`); both are accepted again. A wrapper's own moment now names the
    renewal of its callee at the later time, so a wrapper `h c = (g c; Io.sleep 0; List.length
    (Ref.get c))` of `g c = (Ref.update c push; Io.sleep 0)` publishes `g`'s park as `g` does, with
    no stale hold, and beside a reader fiber it is accepted where it was refused (the fix's code
    review: 32 such programs, each the same in place and copying). Three judgments keep the call's
    time, from the code review of the final form: the others test of a write (`demand`: an
    operand that holds the contents by a name a play renamed is a closure over the handle, which it
    reads where it runs, and a loan keeps its own name, so the later time only refused a writer
    forked by the callee and a closure over the handle, `disjoint`); the capture writes of a known
    function run within a call (`captureCells`: its own renewal stores back what it wrote, so a
    store-back of its plays takes in nothing it wrote after; the later time refused a closure that
    `List.map` or `Maybe.map` runs, which updates one cell and reads another, beside a writer
    fiber); and a writer the call made, which runs after the call (`runEnd`) at the time of the
    call's renewal, so that what it stores back takes in the call's writes (before, it ran at the
    call's time, before the renewal named at the later one, and a callee that forks the caller's
    writer and then updates the cell was refused).

    A name the plays give keeps every old name in its run (`version`), so no rename in this class
    loses a write; only the times were wrong. The class, by where a value written in place is stored
    back and renamed: a writer's run at a played park and at the call's own switch point
    (`runWriter` through `renewHandle`; at the switch point the callee has read nothing yet, so it
    holds no old name), a function a run played (`playRunBegin`, `playRunEnd`), a known function
    run within a call (`captureCells`), the frame's own `Ref.update` and `Ref.modify` (a call of
    their own, at their own time, after every earlier write), a store a closure a holder runs makes
    (a call of the holder: its own time), a `Dict`, record or `Set` contents stored back (the same
    versions), and `renameContents` at a switch point (a rename that kills no name: `dead` stays).
    **A writer that can no longer run** (joined before the call, or cancelled) stays registered: the
    frame does not follow a fiber's end, so it runs at every later switch point, which only adds
    reads and writes to judge (the pessimistic side). It was the rename at the call's time, not the
    run, that hid the write.

12. **A cell two fibers hold: the loan rule** *Withdrawn 2026-12-30 (#3341), whole, with switch points, writers, readers, probes, marks, revocation, `Fn.defect` and *A defect* (d): `runs_on`, `hosts`, `hosts_forked`, `forks`, `starts`, `within`, `kept_out`, `after_call`: no frame follows a cell (item 14, *What goes*).
    The text records the rule as it was built.*
    (the owner's decision on #981: a loan may not stay alive
    across a suspension point or escape; `Ref.update` and `Ref.modify` edit in place when no loan of the
    cell is alive; #2581). A function that writes the contents of a cell the frame made, and goes where
    the walk does not follow it (a spawned fiber, `Task.par`, a list, unknown code, a wrapper a callee
    answers), runs at the frame's **switch points**: no other fiber runs between them.
    *Amended 2026-11-23 (#2613):* only where its holder starts it in a new fiber, unmasked, of the
    scheduler the frame runs under (`Fn.forks`: `Task.spawn`, `spawnDetached`, a race's branches),
    and
    where it can never park that fiber masked or lent to another scheduler; at every other holder it
    shares what it captured (*A defect*, (d)).
    - **A switch point** is a call whose callee may be impure or may suspend (`switchAt`, the effect
      checker's answer, `Dispatch.effectAt`; a module with no effect table: every call). Not only a
      call that suspends: an impure call can run other fibers without one (`Task.fromHost` drains the
      fiber queue where its callback returns), so every `Ref` operation is one. A contract says
      whether its body has one (`Contract.switches`; a worded row's is true).
      *Amended 2026-11-26 (#2697): every form that runs code is one, whatever its syntax.* Each
      effect site the effect checker writes (`Effects.call`) runs code, and the walk asks at each
      one, after its operands and before the code reads them, through one helper (`switchPoint`,
      with `runBegin` and `runEnd` for the writers made in the call): a call (`call`), a method call
      and an operator such as `==` and `<` (`methodCall`), a return-type dispatch `a.make n`
      (`type_dispatch`, a call of the method the binding names), an entry (`entryCall`), and a
      component, which the markup's runtime calls where the markup renders (its effect site is its
      callee's), as a call in a hole of markup is. The runtime's call of a `For`'s or a `Show`'s
      function where the markup renders has no effect site: it is a switch point there where the
      function can run other fibers (`fnSwitches`), or is the frame's own function parameter, whose
      caller judges only what the frame hands it, not the other cells the frame holds there. Interpolation and a `case` run no code: a part
      of `${…}` is a `String`, `Int`, `Float`, `Bool` or `Char`, and a pattern tests a tag or a
      literal. In safe builds `Check.checkCovered` fails on an effect site that a walk evaluated and
      no form asked about, so a form that skips the question fails on its first program. Before, a
      return-type dispatch asked nothing: in a generic that held a loan of a cell across `a.make n`,
      bound to a method that sleeps, no writer ran there and no handle was probed, and the loan
      saw the write of a fiber that ran while the method slept (`run/CellTypeDispatchSwitchLive`;
      `cells.mjs`' `switch.*`).
      *Amended 2026-12-30 (#2834), and withdrawn the same day with item 12 (#3341): no frame follows
      a cell (§13 item 14), so the walk asks nothing at the read. The effect checker keeps the read's
      effect site (`transparent-effects-proposal.md` §14.3 rule 1), which `Ref.with`'s pure function
      refuses when the read is impure. The text as amended:* a read of a thunk (a value with a `where` clause, no
      parameters and no function type, a `top` or `ext_value` reference), or of an `applied`
      function (the same with a function type and a body that is no `lambda`), runs its initialiser with
      the evidence the read hands it, and the effect checker writes an effect site there where that
      code may be impure (`transparent-effects-proposal.md` §14.3 rule 1, amended the same day): the
      walk asks there with no operands. Before, the read wrote no site and asked nothing, so a loan
      held across `z = zeroV` beside a writer fiber was accepted where `make 0` written out was
      refused. Since `Ref.get` went (#3379) a loan lives only in the pure function `Ref.with` hands it
      to, where an impure read of a thunk is refused by the effect checker first
      (`check/bad/ThunkReadInPureCallback`; its pure twin `run/CellThunkReadSwitch`).
      *Amended 2026-12-29 (#3322):* at a field called as a method, `r.f a`, the operands are the
      function `r.f` and the arguments where that function is beni code or held below the frame's
      own parameter or capture (§6 rule 2, *A field called as a method*): what the body stored in
      a cell of `r` does not escape there for `r`'s sake, and the run of a held function is a moment
      its caller judges (item 11, (C) 4).
    - **A writer** (`registerWriter`): such a closure, at a capture whose every handle is one of a
      tracked root the frame made (item 4: not a parameter's, a capture's or an answer's), not shared
      and not marked, where the closure writes the contents in place, lets neither them nor the handle
      escape, hands them to no code that runs it, answers nothing of the capture, renews them with
      captures, its own cells and `outside` only (`capturedSrcs`), writes no parameter of its own,
      and has no mark there. A writer's capture is not shared where it goes out of sight (item 8), and
      its handle and contents are no part of what escapes with it (`closureHeld`; the escape of a
      callee's lost or kept function parameter, `applyAt`). A closure that only stores into the cell
      is no writer: it shares the handle, as before. *Amended 2026-11-22:* a closure that reads the
      contents and neither writes nor renews them, with every other condition of a writer, is a
      **reader**: it is registered and runs as a writer does (it reads the contents at each switch
      point and return point, which a write in place before it is judged against), its capture is
      not shared where it goes out of sight, and it is never revoked: it writes nothing, so another
      holder of the cell sees nothing of it, and it holds no loan across a switch point of its own
      (the mark), lets none escape and answers none. Before, a fiber that only read the cell shared
      the handle, and every writer fiber of it was revoked (blind round AZ's `p5/w6`;
      `run/CellReaderFiber`).
      *Amended 2026-11-22 (#2604): what a reader reads after the frame ends.* A reader can still be
      pending where the frame returns, and reads the cell at any later time: a holder that writes
      in place after the return what it read there writes what the reader still reads. So what a
      reader reads at each return point (its capture at each location its contract reaches, the
      handle among them: `capHeld`, as `closureHeld` reads a closure that goes out of sight) is
      held by it from then on, and escapes where the walk ends (`readersHeld`), after every
      judgment of the walk: the frame's own writes and the writers' runs, which the reader's runs
      judged, are not refused for it, and no handle is shared, so a reader still revokes no
      writer. The contract says that each of those cells escapes (`freshSrc`'s bit, `flag_e` on a
      parameter's or a capture's cells): an answered handle has another holder (`cellResult`), so
      its contents are no cell of the caller's; an answered loan, a loan stored in a parameter's
      or a captured cell, a handle in a record, a list, a `Just`, a dictionary or another cell, and
      a parameter's list the cell was made with, are refused at the caller's write in place, with
      the `List.copy` fix. Before, the reader escaped nothing, and `mk` answering `( r, fiber )`,
      `( Ref.get r, fiber )` or storing `Ref.get r` in its parameter's cell let the caller push
      onto the list the pending fiber then read (`run/CellReaderHeldLive`; `cells.mjs`'
      `reader.*`).
    - **A run of a writer** (`runWriter`) at each switch point after it is made (and at the call that
      made it, where that is one), and at each return point (`?`, the end): as a call that runs it
      within (item 11), it reads what its contract reads of the capture there, its write is a demand at
      that call on the frame's latest version, of what an earlier run stored too (a cell its own
      run made and let escape among it: refused, item 11's amendment of 2026-11-22), judged against the
      call's operands (but a handle read through itself where the callee's parameter there has a cell's
      layout, so the callee follows it and its probes mark it, `followedOps`: a handle at a type variable
      or handed to code the walk does not know is an operand, `run/CellFibersInPlaceLive`'s `generic` and
      `handedOn`; and a closure's capture of the handle, which read the contents where they run, unless the closure answers something of the capture, lets it
      escape or stores it, `keepsCapture`: the callee can hold that loan, or the handle, across its own
      switch points, `run/CellFibersInPlaceLive`'s `getter`; at a return point, the answer) and the writer's other
      captures, and its renewal makes a version that keeps the old contents (`maybe`). So a value taken
      out of the cell and read after a switch point, or handed to it, is refused there, with the
      `List.copy` fix.
      *Amended 2026-12-29 (#3316):* **the old cells a `maybe` renewal keeps are new names where the
      code writes them.** Only the way on
      which the code ran no time leaves them, and a run that wrote the location also renewed it, so
      at a location the code writes (`flag_w`, `flag_s`) they are read as new names after the call
      (`oldNames`), as a path's that leaves the location as it was: the write was judged against the
      call's own read of them. Before, a read of the cell after a `List.map` whose callback ran
      `Ref.modify` was a later read of the list the callback pushed onto (`run/CellModifyRuns`, its
      live twins `CellModifyRunsLive` and `CellModifyRunsLiveOuter`).
      *Amended 2026-11-22 (#2600):* the caller's runs judge the cell's old contents at their own
      locations, as they were before the call. That holds only while the body leaves each old cell
      at its own location, and the body may leave there, across a switch point, a value the caller
      does not name: the stored values of the bullet *What the body stored*, now with `outside` and
      the moved old cells.
      *(Its two-version pass, `within_renews`, is superseded 2026-12-16, #3005: item 11, (C).)* *Amended 2026-11-26 (#2698): every version the call can show it.* **A writer or a reader that
      can run inside a call (one made before the call, or made during it by the callee or by anything
      the callee runs, at any depth) is judged at that call against every version of its cell that the
      frame's loans can see while the call runs: the version before the call, the version after it,
      and each version in between that the callee's contract names.** "The frame's latest version" is
      the version after the call where the call renews the cell, and the writer runs at the callee's
      own switch points, which can come before the callee's store: there it writes the old contents.
      So, where the call is a switch point (`runBegin` keeps the latest version of each tracked root,
      `runEnd`): a writer or a reader made in the call runs on the version before the call and on the
      version after it; a writer or a reader made before the call ran on the version before it at
      the call's switch point (`switchHere`), and runs on the version after it too where code the call
      runs within it renewed its cell (a closure run within, item 11, or a writer's run:
      `within_renews`), since the callee can park after that code ran and no contract of the callee
      names that store; for the same reason the call is then a switch point on the version after it
      for the frame's tracked parameters and captures too (`probeCells`, with *What the body stored*):
      a closure run within that stores a list in a parameter's cell, then a callee that parks, is a
      store followed by a switch point, and marks the handle for the caller's writers. A version in
      between is one the callee made and then parked on: its own store
      into its parameter's cell, which marks the handle where it parks (*What the body stored*), and so
      refuses every writer of the cell (*Revocation*); a store by code it runs within it is one of the
      two above. A run on the version before the call renews no version: the run on the version after
      it keeps the old contents beside its renewal (`maybe`). Item 11 is the same rule for a closure
      run within a call: it is judged at the version before the call's renewal, and the code that can
      renew the cell inside the call before the closure runs holds the handle (an argument, another
      closure's capture, a writer that is an operand), which is a second name of the cell at the
      call: its write there is refused (`disjoint`). Before, a writer made in the call ran once, on
      the version after it, and `forkThenSet r w = (Task.spawn w; Task.sleep 5 ms; Ref.set r [ 9 ])`
      with a loan of the old contents held across the call was wholly accepted, and its writer pushed
      onto the loan while the callee slept (code reader CR11's `writerAfterRenew`, through `Ref.update`,
      a method, a wrapper, a local, a record cell; DIFF in place); and a writer made before a call
      `runSleep s = (s ⊤; Task.sleep 5 ms)` handed a closure that stores a list the frame reads after
      pushed onto that list while the callee slept, and so did the caller's writer where the frame's
      parameter was the cell and the frame read the list after the call (`cells.mjs`' `renew.*`;
      `run/CellWriterBeforeRenew` and its live twin). It is the pessimistic side: a writer made in a call is refused for a loan of
      the old contents also where the callee parks only after its store, and a writer made before a
      call whose closure run within renews the cell is judged on the renewed contents also where the
      callee never parks after it; and a fiber whose `List.foldl` callback inserts a fresh list into
      the cell it captured marks the handle, as two updates in a row do, so it is no writer
      (`run/CellWriterStoresFreshLive`'s `dictFold`, accepted before through this hole).
      *Amended 2026-11-26:* a call in a hole of markup that is a switch point runs where the markup
      renders (*A switch point*), so no writer of the frame's cells runs in another fiber after it: a
      closure the frame makes after such a call is no writer or reader (`registerWriter`). Before, only
      the writers made by then were marked there.
      *Amended 2026-11-26 (#2701, #2702, #2703): to a fixed point, against every holder.* A run can
      happen any number of times and in any order, so what the checker reads of the runs is the
      join over every number and every order, never a fixed number of steps or one order:
      (a) **A repeated run is read to its fixed point.** Where the code that runs a closure within a
      call (item 11) or a writer (this item) can run it again, a location of the cell's contents
      holds, after any number of runs, the old cells of every location the renewal reaches from it:
      the closure of the renewal's location-to-location map (`renewReach`: an entry with no
      renewal keeps its own cells; an entry of the code's own parameters, which its holder hands
      it anew at each run, is not followed). So a later run's write of a location is of the cells
      of every location it reaches (`storedAtoms`), and of each source those name (a cell the code
      made and let escape, `twice`, `outside`); the version after a call that runs a closure within it holds at each location the
      sources of every location it reaches (`closedSrcs`, `renewHandleOf`'s `closed`), and a
      writer's versions reach the same closure a step a run, since (b) runs it again on the version
      its run made; a cell that the written location and another one hold after the same number of
      runs is a cell at two places (`heldTwiceAfterRuns`: a search of the pairs of locations, one
      run back through both renewals at each step, `sameCellAt` at each step); and what the code
      may hand its holder is every location the contents reach (`handsContents`). Before, one
      application of the renewal was read: `Ref.update r λ( a, b, c ) → ( c, List.push a 0, b )`
      run three times by `List.foldl` pushed in its third run onto the old `.1`, which the frame
      held as a loan and printed after (code reader CR12's `rotWithin`, `rotHelper`, the record
      `rotRecord`; TRAP and DIFF in place), and `( List.push b 0, c, d, d )` pushed in its third
      run onto a list the third and fourth parts held too.
      (b) **The writers that can run in one place run to a fixed point** (`runWritersFix`): at a
      switch point, at a return point and in `runEnd`'s passes on the versions before and after a
      call, each writer and reader runs where it has not run yet, and again wherever a run of
      another one changed the cell of any writer, until no run changes the cell of any writer. A run
      reads every cell its code captured, another writer's among them, so the state compared is that of
      every writer's cell, not only its own (*amended 2026-12-06, #2771*: a writer that renews its cell
      from another writer's ran again only where its own changed). *Amended
      2026-11-27 (code reader CR13's U1):* what is compared is the state of the cell, **the map
      from each location of its latest version to the cells that location holds** (`cellAtoms`,
      each atom keyed by its location and read by the cell it names: a version is a new name of
      its origin's cells), never the set of cells of the whole value: a run that only moves,
      copies or renames a cell between locations changes the state, and every other writer runs
      again on it. Before, one sorted set of atoms was compared for the whole cell, and a run that
      moved a cell from one part to another changed nothing the test saw.
      Each run keeps the old contents beside its renewal (`maybe`), so a version only grows, and a
      run that changed its own cell runs again; the result is the join over every order and every
      number of runs. (One closed run of a writer, instead of a run a step, made each version hold
      the sources of every location, which the next run read again at each location: the atoms grew
      by the size of the reach at each run, past the budget for four fibers that each rotate four
      parts.) Each round is work (§8): past the budget the walk gives up and accepts
      nothing. Before, each writer ran once, in the order the frame made them, and `runEnd` read
      whether code run within the call renewed the cell before any of its own runs: an older writer
      never ran on what a writer made in the call moved into its cell (CR12's `oldAfterNew3`: a
      fiber forked before `spawnSleep` pushed onto `.0` after the fiber `spawnSleep` forked moved
      the old `.1` there, the loan of which the frame printed; TRAP and DIFF in place).
      *Amended 2026-12-13 (#2981): a reader's run that reads nothing new.* A reader's run does one
      thing: it reads its capture at the switch point (`readBy`), a read at that time which every
      write and every probe before it, in a context that meets the read's, is judged against
      (§5 test 4; `finishDemands`, `finishProbes`). So where a reader's capture reads now as the
      same root at the same path as at its last run (a `ref`, which holds no closure whose
      captures a read reads again), in the same context, and no write and no probe has a time
      from that run's to this point's (`judgedSince`), the earlier read stands for the new one:
      each write or probe the new read would follow, the earlier one follows too, and the two
      read the same cells. The reader does not run there (`readerSame`); every other reader runs as
      before, and its run is kept for the next point. The writes and the probes of a frame are
      made in the order of their times (`timeOf`), which safe builds check, so the test reads back
      from the last of each and stops at the first one before that run. A writer runs as before:
      its run makes a write. And the state the fixed point compares is kept once for each state a
      call reaches, with a writer's mark its number (`runWritersFix`), not a list of every
      writer's cell made and compared at each writer's check. Before, each reader ran again at each
      switch point, and the check of each writer cost the number of writers: a function that
      spawned n readers of one cell, each spawn a switch point, ran n² reader runs, judged n²
      reads against each later write, and made n³ slices of states: 640 spawn lines took 4.7 s
      (ReleaseFast), 1 000 took 23 s before the budget stopped them (blind round GZ). It is the
      same verdict on every program: a read the rule drops is one an earlier read of the same
      cells in the same context stands for, and a diagnostic names the first read that reaches
      the write, which is the earlier one. `run/CellReaderRunsAgain` and its live twin.
      (c) **A run is judged against everything the call can run.** The operands a writer's run in
      `runEnd` is judged against are those of the call's switch point in `runBegin`: the
      arguments, the callee value (a closure the callee is reads its captures inside the call,
      after a writer it forked ran), and the receiver of a method call. Evidence a call is handed is
      a declared method, which captures no cell of the frame, or the frame's own function parameter,
      which its caller judges. Before, `call` handed `runEnd` the arguments alone, and `k = λw →
      (Task.spawn w; Task.sleep 5 ms; List.length l)`, with `l` a loan of the cell, called with a
      writer that pushed onto it, counted the pushed list (CR12's `calleeCapture`; TRAP and DIFF in
      place). *Amended 2026-12-29 (#3322):* the receiver of a field called as a method whose
      function is beni code, or is held below the frame's own parameter or capture, is no operand:
      the function the field holds is (§6 rule 2, *A field called as a method*).
      (d) **A later run reads what an earlier run wrote and left** (#2708). Where a call runs a
      closure within it and can run it again (no holder on the way runs it once, `Fn.once`:
      `runsOnce`), a write of a captured cell's contents at a location that a way of the closure
      does not store back leaves the written value in the cell under its old name, and the
      closure's next run reads it there as the old contents: the write is refused on every way that
      leaves it, as two calls in a row are. *Amended 2026-11-27 (code reader CR13's U2):* two rules
      cover every way. Where no way of the closure renews the location (a store renews every
      location of the contents, item 3), the call refuses the write (`later_use`, `kept_written`).
      Where some way renews it and another way does not, the closure's own walk reads, at each
      return point, the cell as that way leaves it (item 7), the written value under its old name
      among it, and refuses the write there (`later_use`; `if i > 5 then Ref.set r [ 0 ] else ⊤`
      after the write, CR13's `condStore`, `run/CellOneCellTwoPlacesLive`'s `condStore`).
      A write the closure stores back (`Ref.update r λl → List.push l x`) is read under
      its new name by the next run, as plain code reads the value it stored. Before, the write was
      judged once, against the call's other operands and the frame's later reads, and `List.map
      [ 1, 2 ] λ_ → (l = Ref.get r; s = ints l; _ = List.push l 45; s)` printed `1 1,45` in place
      for `1 1` (blind round DA: `List.map`, `foldl`, `indexedMap`, `Dict.map`, a helper that
      calls twice, recursion, `Task.repeat`, `Task.retry`, `Semaphore.withPermit` and `Log.span` in
      a map; lists, nested lists, record fields, `Dict`s and `Set`s; `cells.mjs`' `fixed.kept.*`).
      A writer fiber that does the same is refused by its own runs at the frame's switch points.
      Two shapes need no rule of their own. A version between a closure run within and the
      callee's own later store into the same cell (`g r c = (c ⊤; Task.sleep …; Ref.set r [ 9 ])`)
      needs two names of one handle at the call, the argument and the closure's capture, which item
      11's apart-arguments rule refuses (`disjoint`) or shares (CR12's `between` programs). A
      writer that the callee forks again where the frame registered it already runs on the version
      before the call at `runBegin`, and a version after the callee's own store that a fiber could
      see needs a park after the store, which is the mark (*What the body stored*) and revokes every
      writer of the cell (`run/CellFixedPointRuns` pins both).
      *Amended 2026-11-27 (#2710, #2709): one cell at two places is decided on cells.* (e) **Two
      names of one cell are one cell.** Every check that asks whether one cell is at two places, or
      whether anything changed, compares cells by the cell they name and the location that holds
      them, never by an atom's name: a version is a new name of its origin's cells, and the way an
      atom was read (`via`), the time its old name died (`dead`, the new name a run's store gives a
      written location, §5.1), its probe name (`ren`) and its arm are no other cell (`sameCell`;
      two positions of one match of a list are two cells). Three checks read it. A run of a writer,
      and a closure run within a call (item 11), that writes a location of its captured cell's
      contents is refused (`disjoint`) where another location of the contents that can hold the
      same cell (`sameCellAt`) holds a cell of the written one now (`heldAtOther`), or where the
      contents of another cell the frame follows (a handle a call answered, or one of a tracked
      parameter or capture, at its latest version, whoever holds it) hold one (`heldInOtherCell`):
      the write changes both, and a holder reads the other under the name it has there.
      *Amended 2026-11-27 (#2712, code reader CR14's U2):* before, only one cell's contents were
      compared, and one list in two cells was refused only because every way to put it in both
      after the writers were made is an operand of a switch point (`Ref.set r2 (Ref.get r1)`,
      `Ref.update r2 λ_ → Ref.get r1`; `run/CellTwoCellsOneListLive`). The pairs
      `heldTwiceAfterRuns` searches meet where two entries hold one cell now, as well as where both
      steps name one entry (`StartCells`): a renewal before the runs can have put one cell at two
      places. And the fixed point's state is the map from each location to its cells ((b)). The other
      test of two atoms, `overlap`, reads the root, the entry and the path, which name the cell
      already: a version holds its origin's atoms (`versionOf`: every entry an alias), and an entry
      that a write gave a new name (`.version`, §5.1: a location a callee wrote and answers,
      `renewHandleOf`; the storage of a push or an update) holds an atom of that new name **and its
      old names beside it, each with `dead` set** (`oldNames`). So `overlap`, which compares by
      name, meets a holder of the old cells through the old names, and a new name is never the only
      name of a cell that had one; safe builds check that every such entry keeps them, or a name of
      the cell that covers them (`checkOldNames`, §9, §8 *A run keeps each name of a cell once*,
      amended 2026-12-22, #3058; *amended 2026-11-27*, code reader CR14's U1: before, this text said a
      version holds no atom of its own name, which `renewHandleOf` never kept). `overlap` passes
      over `via`, `dead`, `ren` and the arm; `dupOverlap` tells two
      readings apart through a root only where that root's own atoms say its parts are apart
      (`linear`, `viaApart`). Before,
      each writer's write was judged at its own location (`argLeaves`' answer for that location
      alone): after the frame's `Ref.update r λ( x, _ ) → ( x, x )`, a writer fiber that pushed
      onto `.0` and one that pushed onto `.1` ran at one switch point, the first run's store gave
      `.0` a new name of the list, and the second run read `.1` under the old name at the same
      time, which no later read compares; both pushed onto one array (blind round DD's
      `writersAfterMove`, 254 TRAPs of 2 400 generated programs: a record update, a third writer
      fiber, a `Task.race` branch; blind round DF's `writersBeforeDup`, two writers made before a
      store of `( a, b, a )` directly, in a helper and in a fold; `run/CellOneCellTwoPlacesLive`,
      `cells.mjs`' `twice.*`). It is the pessimistic side: a writer fiber is refused where the cell
      holds one list at two parts, though another fiber's order could never let both writes meet,
      and so is one whose mover a later fiber is (blind round DD's `o3`, `o4`, which the old order
      of the runs accepted).
      *(Superseded 2026-12-16, #3005: item 11, (B) to (D).)* *Amended 2026-12-13 (#2977): a write the callee parks after.* **A contract says, per parameter
      location, whether the body writes it in place and then reaches a switch point while a cell of
      its caller can still hold the written value under its old name, and renews that cell after**
      (`Contract.flag_q`, `Q` in the dump; no read at the call). The body cannot see what its
      caller's cells hold: a tracked parameter's or capture's cell that holds, at a switch point, old
      contents that no write so far reached (`entryHeld`) can hold any value of the caller, the one
      written among them. Where the body renews such a cell after that switch point, on some way
      (`renewedAfter`: its value at a return point is not the one it held there, through renames at
      switch points only), the caller's version after the call names what the body stored, not the
      written value, and nothing in the caller reads the cell as it was while the body was parked.
      So each parameter or capture location that a write before such a switch point reaches, on a
      way that can make both, has the flag (`parkedAfter` at each switch point, `finishParkedAfter`
      at the end; `markAtoms`, through a local as the write flag goes). A cell the body renewed
      before the switch point holds what the body stored, which *What the body stored* judges; one
      the body never renews after it keeps the written value in the caller's version after the
      call, where the caller's later reads and runs see it. A write is the body's own, a callee's,
      a closure's run within, or a function's handed the location, and a callee's, a closure's or a
      handed function's write of a location that has the flag in its own contract is followed by a
      switch point inside that code (`Demand.parks`; one write reached two ways is one write that
      parks where either way does). **At a call that is a switch point where a
      write made in the call has `parks`** (`runEnd`), the callee can park after its write and
      before its store, while the frame's cells are as they were before the call: that is a switch
      point of the frame's own, at a time after the call's writes (`parkedRuns`): `parkedAfter`
      notes it with those versions, and each writer and reader runs there, to the fixed point, on
      them. What a run reads there of a value the call wrote is a later read of the write (§5 test
      4), and the write is refused, with the `List.copy` fix. A writer's write there was refused
      before, by the call's operands; its read of a part the call wrote was not. A reader writes
      nothing, so before, nothing at the call compared what it read with what the call wrote: it ran
      on the version before the call at the call's switch point, before the call's writes, and on
      the version after it, where the renewal names the written value under its new name (§5.1). The
      caller stored `l` in `r`, a reader fiber held `r`, and `pushPark r l` with `pushPark c x = (x2
      = List.push x 5; Io.sleep 20; Ref.set c x2)` was wholly accepted: in place the reader printed
      `1,2,5` where copying prints `1,2`; the writer form was refused. So it was since a reader
      shared nothing (cb4b32d58a, 2026-11-22); before, a fiber that read the cell shared the handle,
      `l` escaped, and the write was refused. The flags of a contract were a `u8` whose eight bits
      were all in use: they are 16 bits (`Contract.Flags`), and a block is version 7 (§7.1). It is
      the pessimistic side: the cell that holds old contents need not hold the written value; the
      runs read the versions before the call, though the callee can have stored before its write;
      and a write followed by a `Ref.set` of its new name has the flag, since the store is itself a
      switch point (*A switch point*) where the cell still holds its old contents, so `setPush c x =
      Ref.set c (List.push x 5)` called while a reader fiber holds the caller's cell, which holds
      `x`, is refused, as the same line written in the caller is. A body that writes the cell's own
      contents through `Ref.update` and then parks has no flag: the written contents are what the
      update stored. `run/CellCalleeWritesBeforePark` and its live twin. No page has the form: a
      `browser-inline` page that starts a reader fiber, from a command's work or at the mount, is
      refused already where the entry's function hosts it (*A defect*, (d)).
      *(Superseded 2026-12-16, #3005: item 11, (B) to (D).)* *Amended 2026-12-13 (#2989): the cell's own contents, written.* **A write of contents the cell
      still holds, under a name it had before the write, is a write a switch point follows too, whatever
      the body stores after it.** The amendment above read, at the switch point, only old contents that
      no write so far reached (`entryHeld`), on the ground that a written one is the body's own value,
      which a store of the cell's row put back. That holds where the cell took the written value after
      the write (`Ref.update c λl → List.push l 1`, a store of the write's answer: the cell holds a
      version's new name, given where the renewal stored it), not where it holds a name it had before
      the write: the root's own name, from the frame's entry, after a write in place that stored nothing
      back (`_ = List.push (Ref.get c) 3`, an answer bound and never stored, `List.set`, a write through
      a view of the contents, a field of a record in the cell, `Set.insert`, `Dict.insert`, a method or
      a helper that does one of these), or a version's name after a later write of what the version
      stored (`Ref.update c λl → List.push l 3`, then `_ = List.push (Ref.get c) 8`). At a switch point
      after such a write the cell holds the written value, and each fiber of the caller that runs there
      reads it. Where the body stores into the cell after the switch point, the caller's version after
      the call names what the body stored, and the caller's runs read the version before the call at
      the call's switch point, before the write, and the version after it, which holds no written cell:
      no run read the contents during the park, and the write was accepted while a reader fiber printed
      `4,3` where copying prints `4` (blind round HI: 424 of 2 000 generated programs through a callee,
      one of another module, a second callee and a local closure, at every switch point, with a reader
      or a writer fiber of the caller). So an old cell counts at the switch point where no write reached
      it or where one reached it after the name the cell holds it by was given (`writtenStale`; a
      version records the walk's time where it was made, `Root.named_at`, and the root's own name is
      from the entry): **the version after the call does not stand for the versions during it.** The
      flag goes on the write, and the caller's `parkedRuns` reads the versions before the call after
      the write. A write in the very call that made the version is before its name: a callee that
      stored the cell and then wrote what it stored without storing again leaves the written value in
      the cell where it returns, which its own return point reads (item 7), and is refused there. The
      writer form came in with the writers (9c62bf83bc, 2026-11-20), the reader form where a reader
      stopped sharing (cb4b32d58a, 2026-11-22). It is the pessimistic side: `push1 c = Ref.set c
      (List.push (Ref.get c) 1)` has the flag, since its store is a switch point after the write, where
      the cell still holds the written list, as the same line written in the caller is refused where a
      reader fiber holds the cell; `Ref.update c λl → List.push l 1` has none. **After the runs
      at the park, a cell the call did not renew holds what the runs left in it** (`parkedRuns`): the
      callee does not reach it after its park, so what a writer wrote and stored there at the park is
      what the cell holds from then on. Before (the lane's adversarial reviewer), each root went back
      to its version after the call, which for such a cell is the version before the runs, whose
      contents the runs had written in place: a later read of that cell read them as written, and a
      writer fiber that kept a cell of its own refused a call that never touched it
      (`fwSort r 0` beside `Ref.update s λq → List.push q 7`). A cell the call renewed keeps its
      version after the call, as before. **At the callee's park in a call, only the call's writes
      whose code parks after them come before it** (`QPoint.call_lo`): a write of the call without
      `parks` can come after the park, so the flag of the frame's own contract is not put on it
      there (it is at a later switch point of the frame, as any write), and a wrapper's contract
      says what its callee's says: `go c x = Lib.act c x` of `act c x = (x2 = List.push x 5;
      Io.sleep 20; Ref.update c λv → List.push v 6)` publishes `π1◆ W` and `π2 WQ`, as `act` does.
      Before this amendment the wrapper had no flag at all: `act`'s write had reached `c`'s
      contents, so the cell did not count at the call's park, and the flag on `x` was lost through
      the wrapper (a local function, a method, a second helper). No program was found that reached
      a wrong answer through it (where the caller's cell holds `x`, the call is refused
      `disjoint`), but a caller that held a copy of `x` in a cell a reader fiber read was accepted
      through the wrapper and refused at a direct call of `act`; now both are refused (blind round
      GZ's `ford` sweep: 36 of its dead twins), the pessimistic side #2977 names: the runs at the
      park are judged against every write of the call, `act`'s `Ref.update` among them, though it
      comes after the park. `run/CellCalleeWritesOwnContents` and its live twin. No page reaches the form: a command's work
      that spawns a reader or a writer of a cell it made is refused where `Cmd.perform` hosts it (*A
      defect*, (d)), with the rule or without it.
    - **A probe** (`probeCells`): at each switch point, the contents of each handle of each tracked
      parameter and capture, as they are, against the call's operands (as above) and every escape so
      far, and at the end against every later read (`finishProbes`, with `Atom.ren`, below). A refused
      probe is no diagnostic: it is the **mark** (`Contract.flag_m`) on the handle in the contract, which
      says that the body holds a value taken out of the cell across a switch point. After the probe the
      contents get a new name for probes alone (`renameContents`): each copy in the version holds the
      time (`Atom.ren`), so a value taken out of the cell after the call is no value taken before it.
      No rename is a write (`dead` stays: a write before the call is judged against reads after it as
      before) and none is a renewal (`onlyRenamed`, item 3).
    *(Partly superseded 2026-12-16, #3005: item 11, (C), last paragraph.)*
    - **What the body stored escapes at a switch point** (`escapeStored`, from `probeCells` and from a
      call in a hole of markup). At a switch point, the contents of each handle of a tracked parameter
      or capture that are not the cell's own old contents at their own locations (`storedAt`: a value
      the body stored there, a cell it made, another root's cells, `outside`, and an old cell of the
      contents that the body moved to another location that can hold it) are in the cell while
      another fiber runs, which can take a loan of them through another holder of the handle; the
      caller judges only the old contents at their own locations (its runs, probes and marks), and learns what the body stored only where the body ends. So they escape
      there, and a later write of them in place is refused: a writer that stores, parks and writes
      what it stored is no unit of one run (`run/CellStoredParkedLive`). It is the pessimistic side:
      a body that stores into a parameter's cell and then makes any call that may be impure lets the
      stored value escape for its caller too, even where no other fiber holds the cell (#2592).
      *(Superseded 2026-12-16, #3005: item 11, (B) to (D).)* *Amended 2026-11-21 (#2592): the holder judges it.* What the body stored still escapes at a
      call in a hole of markup, and at a switch point where an operand of the call can read the
      contents there (the probe's operands: a closure that captured the handle, code that does not
      follow it): that code runs in this fiber between the store and the write and can keep what it
      takes. At any other switch point the body notes what it stored in each handle of a tracked
      parameter or capture (`noteParked`), and a later write of it in place, at or after that switch
      point (the switching call's own write among them), puts `flag_p` on the handle
      (`parkedWrite`). A writer of the cell that runs while the body is parked writes the stored
      value in place, which another holder of it sees (a value the body was handed or captured, a
      list it stored in another cell too, its answer): the handle has the mark, and the holder's
      writers of the cell are refused. The body accepts the write; the holder judges it where it names the handle
      (`parkedHeld`): another operand of the call that reaches the handle (a closure handed beside it
      that captured it, a second name of it) refuses the call, as that code runs between the store
      and the write; a parameter's or a capture's handle puts `flag_p` in the holder's own contract; a
      root the frame made and follows, with no other holder, is fine, since a fiber that could take
      the stored value while the body is parked holds the handle: a closure that captured it went
      out of sight and shared it (item 8), or a writer, which runs there and holds no loan across a
      switch point of its own (the mark); any other holder, or a handle the frame does not follow,
      refuses the call. A function whose contract has `flag_p` on a capture's handle is no writer,
      and is refused where it goes out of sight (`storesParked`); one with `flag_p` on its own
      parameter's handle is refused wherever it flows as a value (`paramsParked`), since only a call
      of it names what the holder hands there. So `g r = (Ref.set r [ 9 ]; _ = List.length (Ref.get r); ⊤)` and
      then `Ref.update r push` in the caller is accepted, and so is a helper that stores, parks and
      writes what it stored when its caller's cell has no other holder (`run/CellStoredThenSwitch`);
      a spawned closure that does it, a helper called while a reader fiber holds the cell, a
      callback that captured the cell and runs between the store and the write, and such a helper
      handed as a value, are refused (`run/CellStoredParkedLive`, `run/CellStoredThenSwitchLive`;
      the lane's second adversarial reviewer found the last two, 32 programs, and a third one the
      writer fiber that pushes onto a list the helper stored while its caller still holds it, 20).
      *Amended 2026-11-22 (#2600): what the body stored is read by its location.* Before, the body
      noted no atom of `outside` and no atom of the cell's own old contents, at any location. So a
      body that stored a top-level list in the cell and parked (`Ref.set r big; Task.yieldNow ⊤;
      Ref.set r [ 0 ]`) had no mark, and the caller's writer fiber pushed onto `big` in place during
      the park; and a body that swapped the two parts of a pair, parked and swapped them back had a
      renewal that names each part's own old cell and no mark, and the writer fiber pushed onto the
      first part, which held the second part's old list, a loan the caller read after
      (`run/CellParkedOutsideLive`, `run/CellParkedMovedLive`). Now each location of the contents is
      read on its own (`storedAt`): an atom of the cell's own old contents is passed over only at its
      own location, or at one that cannot hold that cell (`sameCellAt`: a list above or below it, a
      field slot beside it), and `outside` is noted. Noted, a
      value marks the handle (`flag_m`), so the holder's writers of the cell are refused, and a
      later write of it in place puts `flag_p` on the handle, as for any stored value. An
      `outside` atom does not escape where an operand can read the contents: no write of it in place
      is accepted in the frame (§5 test 1), so its escape says nothing; its mark does. A summary
      location holds many old cells at one location, and the caller's runs read all of them there.
      It is the pessimistic side: a body that parks with a top-level value in its parameter's cell, or
      with two of its parts swapped, marks the handle even where it puts them back before the caller
      sees the cell (`cells.mjs`' `park.*` dead twins with a writer fiber).
      *(Superseded 2026-12-16, #3005: item 11, (B) to (D).)* *Amended 2026-12-12 (#2967): a share one run makes is a holder for every later run's parked
      write.* The holder judges the parked write (`parkedHeld`) against the handle as it is before
      the call: that is every holder a run can meet only where the code runs once. A call that runs
      the code within it can run it again (no holder on the way runs it once, `Fn.once`:
      `runsOnce`), and a run can give the handle another holder — a queue, a fiber, a `Deferred`, a
      record stored where the walk does not follow it, any share of item 8 that the code's contract
      carries — on one way, while a later run, on another way or after the share on the same way,
      stores a value, parks, and writes the value in place: the other holder takes a loan of the
      stored value across the park, and the write changes it. Item 11's fixed point carries what a run
      leaves in the cell (the renewal, (a); a write left under its old name, (d); a cell it made and
      let escape, a cell at two places) but not who holds the handle: in the code's own walk each way
      starts from the capture as it came, unshared (item 6, *A share is of the arm it is in*). So at
      such a call the holder judges each such handle again once the call's own shares are made (the
      capture's escapes, `captureEscapes`; a renewal it does not follow, `captureCells`; what the code
      hands on, `flowRenews` and `flowCaptures`): where one of them shared it, the call is refused
      (`parkedAgain`). And once more where the call has flowed every operand and made its renewals
      (`parked_runs`, `parkedRunsAfter` in `applyAt`): the callee can hand what one run answered or
      stored to another function it runs, which shares it, before the next run (`both f g = (x = f
      1; g x; f 2)` with `f` answering the handle in its first run and `g` offering it to a queue; the
      lane's adversarial reviewer, wholly accepted while `f` flowed before `g`, refused in the other
      order). Before, `List.map [ 1, 2 ] λi → if i == 1 then (_ = Queue.offer gq r; 0) else
      (Ref.set r l3; Task.yieldNow ⊤; Ref.update r λl → List.push l 9; 1)` was wholly accepted, and a
      consumer that took the handle from the queue in the first run read `l3` across the park of the
      second and saw the push (blind round GF: `List.map`, `foldl`, `filterMap`, `indexedMap`,
      `Dict.map`, a user runner, recursion, `Task.repeat`, `Task.retry`; a queue, a fiber, a
      `Deferred`, a record, `Maybe.map`, a pair; a yield, a sleep, a join; TRAP under
      `--sanitize-lists`). With the sharing way first in the source, the frame-wide share mark hid
      it until item 6's amendment of 2026-12-11 (#2964); with the other order it was accepted since
      this bullet's amendment of 2026-11-21 (#2592). The other facts a run makes that a later run's
      judgment needs are each carried already: a renewal, a write left in the cell, a cell made and
      let escape, one cell at two places (item 11, (a), (d), (e)); a mark, which is a fact of the
      contract on every way and marks the holder at each use (*Marks reach the frame*); a value
      stored and parked on in one run and written in a later one, which the later run writes through
      the renewal, where the sharing run's `outside` stands (shareCell's version) and refuses it; a
      writer or a reader, which no run of such code registers, since its capture is no root the frame
      made (`registerWriter`), so its fork is a share and this rule. It is the pessimistic side: a
      function that shares the cell on one way and stores, parks and writes on another is refused at
      a holder that runs it once but is not known to (`runIt f = f ⊤`, `Maybe.map`), as item 11 (d)
      refuses a write left in the cell there; and one whose later run writes the stored value before
      its park (`Ref.set r l3; Ref.update r push; Task.yieldNow ⊤`) is refused too, since the
      `Ref.update` is itself a switch point (*A switch point*) with the stored value in the cell, as
      the same run is refused where the handle was shared before the call (#2968).
      `run/CellSharedInEarlierRun` and its live twin, `browser/inline/CellSharedInEarlierRun` and
      its live twin.
      *(Superseded 2026-12-16, #3005: item 11, (B) to (D).)* *Amended 2026-12-13 (#2976): a write between the store and the switch point.* **A switch
      point reads what the body stored in each handle of a tracked parameter or capture, as a later
      read reads a written value (§5 test 4).** A value the body stored and then wrote in place
      before the switch point is in the cell there under its old name: a fiber that holds the
      handle and reads the cell at the switch point reads the written value where the copying
      program reads the stored one, and where the body is cancelled there (a lost race, a timeout,
      a scope's exit, `Task.cancel`) its later store never runs and the cell keeps the written
      value for good. So where a write earlier in the walk, on a run that reaches the switch point,
      reaches a value the cell holds there under a name that write did not make old, the handle has
      `flag_p` (`parkedBefore`, at every switch point where `probeCells` reads what the body
      stored, and at a call in a hole of markup), and the holder judges it as it judges a write at
      or after the switch point (`parkedHeld`, `storesParked`, `paramsParked`): a spawned closure,
      a race branch, a `Task.par` half, a timeout body and `Task.spawnIn` are refused where they go
      out of sight, and a helper called directly while its caller's cell has no other holder is
      accepted. A value written and then stored under the write's new name (`l2 = List.push l 5;
      Ref.set r l2; Task.yieldNow ⊤`) is no read of the old one: the write gave the old name its
      `dead` time, and `isOld` passes it over. Before, only a write at or after the switch point
      put `flag_p` on the handle (`parkedWrite`), and a write between the store and the switch
      point was judged in the body's frame alone, where the stored value is a cell the body made,
      named to the holder by the renewal (item 11), and nothing after the write read the cell. So
      it was since item 11 let a closure write a captured cell's contents (2026-11-20); before,
      the store let the value escape, and the write was refused. `f = Task.spawn λ⊤ → (l = [ 1, 2
      ]; Ref.set r l; l2 = List.push l 5; Task.yieldNow ⊤; Ref.set r l2)` was wholly accepted, and
      the frame that read `r` at its own yield printed `1,2,5` in place where copying prints `1,2`
      (blind round GW: `Task.spawn`, a spawned helper over its parameter's cell, a race branch, a
      `Task.par` half, a timeout body, `Task.spawnIn`; stores by `Ref.set`, `Ref.update`,
      `Ref.modify`; writes of a list, a record, a field's list, a `Dict` and a method; switch
      points yield, sleep, `Log.span`, `Log.annotate`, `Task.scope`, `Semaphore.withPermit`,
      `uninterruptible`, a method that yields, `Task.timeout`; readers the frame, a reader fiber,
      the frame after a cancel; and a `browser-inline` page). The other orders of a store (S), a
      write in place of the stored value (W), a switch point (P), a renewal (R) and a cancel (C)
      in one body are each read by this rule or one before it: W S P stores the write's new name,
      no read of the old, and a store of the old name after W reads a written value (§5 test 4);
      S P W is `parkedWrite`; S W P is this rule; S W R P, where R stores the write's new name or
      another value, is this rule at R, since every `Ref` operation is a switch point (*A switch
      point*) and the cell holds the written value under its old name there; S R P, where R is a
      `Ref.update` or `Ref.modify` that writes the stored value, is the update's own switch point
      (#2968); and C at P is P, since what reads the cell after a cancel reads what the cell held
      at P. It is the pessimistic side: a spawned body that stores, writes and parks is refused
      though no other fiber reads the cell while it is parked, as one that stores, parks and
      writes is, and so is one that stores the write's new name over it at once.
      `run/CellStoredWrittenBeforePark` and its live twin,
      `browser/inline/CellStoredWrittenBeforePark` and its live twin.
      *(Superseded 2026-12-16, #3005: item 11, (B) to (D).)* *Amended 2026-12-14 (#2992): what the body stored at a switch point is in its renewal.* **What
      the body noted at a switch point in a cell of a tracked parameter or capture (`noteParked`) is
      in the renewal it publishes for that cell (item 3), beside what each return point leaves there,
      in every path whose arm the switch point can be on (item 13)** (`notePark`, `park_locs`;
      `publishRenew`, `publishPaths`). Every fiber, sink and callback that holds the handle can run
      at that switch point, read the cell and keep what it read: a reader fiber that answers what it
      read or stores it in another cell, a fiber that takes the handle out of a queue, a `Deferred`,
      a cell of the cell, a record, a `Dict`, a `Maybe`, a tuple or `Task.par`, a `Log` sink, a
      `Task.soon` callback. The mark says that the body holds a value across the switch point, which
      revokes a registered writer or reader (*Revocation*); it says nothing of what the cell held
      there, and the 2026-11-21 amendment above let the holder judge only a write the body itself
      makes of the stored value (`flag_p`). Where the body renewed the cell after the switch point,
      no return point held the stored value, the caller's version after the call named the
      renewal, and the version before the call the old contents: neither is the version during the
      call, and the caller's later write in place of the value was accepted while the observer kept
      it. `stash r l = (Ref.set r l; Task.yieldNow ⊤; Ref.set r [ 9 ])` called while a fiber spawned
      before the call answered `Ref.get r`, then `List.push l 7`: in place the fiber printed `1,2,7`
      where copying prints `1,2` (blind round HQ: 74 programs, the renewal by `Ref.set`,
      `Ref.update`, `Ref.modify`, a copy, an `if` arm, a second park, a second call and recursion;
      the stored value the caller's or one the callee made and answered, in a record, a pair, a
      `Dict`, a nested list or a function value in the cell; the callee called directly, through a
      closure, a partial application, a function value, `List.map`, `List.foldl`, `Maybe.map`,
      `Task.scope`, `uninterruptible`, `bracket`, `onExit`, `Log.span`, `annotate`, `withSink`, a
      lambda applied at once and a local function). Now each such value is a source of the renewal
      too, marked as one the body held there and not where it returns (`Src.parked`, `parkSrcs`; a
      block is version 8, §7.1), and every rule that reads a renewal reads it as a source of what the
      call stores: where the caller's cell has another holder (item 8) or is no tracked root whole,
      it escapes (item 5); a function value's renewal escapes or shares as items 9 and 11 say
      (`flowRenews`, `flowStored`, `capturedSrcs`). Only a caller that follows the cell reads it
      apart (`renewHandleOf`, `expandHeld`, `parkedAtCall`): no version names it, since the cell
      does not hold it after the call; where the cell is a root the caller made, every holder that
      can run at the callee's park is the caller's own, and the mark revokes each writer and reader
      of it (*Revocation*); where it is the caller's own parameter or capture, the caller holds the
      value in the cell at the call as at a switch point of its own: a later write of it in place
      puts `flag_p` on the handle (`noteParked`, `parkedWrite`), and its own renewal names it as held
      there, for its caller (a wrapper, a second level, a method, `where` evidence, a closure). The
      other kinds of the switch point need nothing more: where an operand can read the contents
      there, what the body stored escapes already (above); a write of the cell's old contents before
      the switch point is `flag_q` (*A write the callee parks after*). It came in with the
      2026-11-21 amendment (de8e09e365): before it, what the body stored escaped at every switch
      point. It is the pessimistic side: a closure that a holder runs, and that stores one of its
      own parameters in a cell it captured and parks, makes the renewal one the frame does not
      follow (`capturedSrcs`), so the cell is shared and what the holder handed escapes, also where
      nothing else holds the cell (`List.map items λit → (process status it; List.push it 0)` with
      `process` storing, sleeping and clearing). A first version kept the parked values in the
      caller's version after the call, which refused `run/CellParkedMoved` and
      `run/CellParkedOutside`, whose callers have no other holder.
      `run/CellStoredParkRenew` and its live twin,
      `browser/inline/CellStoredParkRenew` and its live twin.
      *(Superseded 2026-12-16, #3005: item 11, (B) to (D).)* *Amended 2026-12-14 (#2995): a parked source is never what the location holds after the
      call, and never the location's own old contents.* **Every rule that reads a renewal as what the
      location holds after the call reads its held sources only: the version (`expandHeld`), and
      whether the renewal names the location's own old contents, which decides whether a call that
      may not run the closure keeps them (`selfRenew`, item 11's `maybe`). A source parked at the
      location of its own old contents is not noted at all, at a callee's park as at the body's own
      (`parkedAtCall` reads what it notes through `storedAt`, as `probeCells` does): what another
      fiber reads there is the old contents, which the caller judges at their own locations. And two
      sources are one only where they are one in every field (`Src.eql`); where a held and a parked
      copy of one source meet, the held one stands (`closedSrcs`' `addSrc`, item 12 (a)). The closure of
      a renewal over runs (item 12 (a)) reaches through held sources only: what a run leaves at a
      location is what the locations its held sources name hold after the earlier runs, and what it
      parks there is, parked, what the locations its parked sources name hold before the first run
      and after the earlier runs
      (`renewReach`'s `held`, `closeHeld`), which is also what a frame whose own parameter or capture
      the cell is holds at the call (`parkedAtCall`'s `closed`).** Before,
      `parkedAtCall` noted a closure's parked `Ref.get r` stored back into `r` as a parked source of
      `r`'s own old contents (`π1◆ := fresh1 π1@1~`), `selfRenew` read it as a held one, so a holder
      that may run the closure no time at all (`List.map []`, `Maybe.map Nothing`, `List.foldl`, a
      user `runIf False`) kept no old contents, `expandHeld` dropped the parked source, and a loan of
      the old contents was pushed onto in place while the cell still held it; and `addSrc` kept the
      first of a parked `X~` and a held `X` that the closure of a two-cell rotation named, which
      `expandHeld` dropped, so the version after two runs missed `X` (code reader CR45, 21 programs,
      node and `browser-inline` pages). A first fix that kept the held copy but still reached through
      parked sources read the second part's old cell, which `copied` stores in the first part and
      parks on, as held in the first part after the runs, and refused `run/CellParkedMoved`. `run/CellParkedSelfMaybe` and its live twin,
      `run/CellParkedClosedRuns` and its live twin, `run/CellParkedClosedFirst` and its live twin,
      `browser/inline/CellParkedSelfMaybe` and its live
      twin.
      *(Superseded 2026-12-16, #3005: item 11, (B) to (D).)* *Amended 2026-12-14 (#2996): a callee's write of what it parked is judged in every frame.* **A
      call whose callee writes in place a value it stored in a cell before another fiber could run
      (`flag_p` on a handle), and a function that does so in a cell it captured (`storesParked`), are
      judged in every frame, also one that follows no cell (`cells_any`): where the frame does not
      follow the handle (a maker answered it after a closure over it went out of sight, the escape
      bit of its `fresh!` source; an unknown function parameter's answer; a method or `where`
      evidence that made it), some holder of it is out of sight, and the write is refused
      (`parkedHeld`, `parkedAgain`).** Before, the four checks ran only in a frame that followed some
      cell, so `p = mkF ⊤; k = mid p.0`, with `mkF` answering a cell beside a fiber that reads it and
      `mid` storing a list there, parking, renewing and pushing onto the list, was accepted, and the
      fiber printed the pushed list (blind round HS, 175 programs over 22 routes, a service and a
      `browser-inline` page; it predates the 2026-12-14 amendment above). The maker's answer names
      the escape already (`fresh!`): nothing more is recorded there. `run/CellParkedUntracked` and its
      live twin, `browser/inline/CellParkedUntracked` and its live twin.
    - **Marks reach the frame** (`applyMarks`, `markHandles`): a callee's or a closure's mark on a handle
      it is handed or captured marks the holder: a parameter's or a capture's in the frame's contract,
      a root the frame made in `cell_marked`. So does a call whose contract hands a cell's contents to a
      function that can run other fibers while it holds them (`Fn.supply` naming a location below the
      handle, a function with `switches`, any function the walk does not know; the frame's own function
      parameter is judged by the frame's caller through the supply it publishes): `Ref.update r λl →
      (Task.fromHost …; List.push l x)`. *Amended 2026-11-26 (#2697):* a function value of no
      claim (`outside`: a top-level value that computes a function, a function in top-level data,
      (d)) is one the walk does not know, so `fnSwitches` answers that it can switch, as
      `valRunsOn` and `flowUnknown` read it. Before, it answered that it could not.
    - **Revocation** (`revokeWriters`, at the end of the walk): a writer is refused where it went out of
      sight if its cell got another holder at any time (item 8), the frame answers its handle, or a
      holder of the cell has the mark. A reader is not revoked for another holder or an answer of
      its handle: what it read at each return point escapes instead (the reader amendments above).
      *Amended 2026-11-22 (#2604):* a reader is revoked where a holder of its cell has the mark. The
      mark says that a holder keeps a value taken out of the cell across a switch point, and a reader
      that went where the walk does not follow it can run there even inside a function the frame
      hands a cell's row (`Ref.update`, `Ref.modify`), which cannot suspend: a synchronous call of
      code that keeps it runs it, between the function's write in place and the store-back. The
      frame's walk does not see that switch point (it is in the function); the mark is what reaches
      it (`applyMarks`). Blind round BP's sink, `Log.setSink λe → … Ref.get r …` beside
      `Ref.update r λl → (l2 = List.push l 5; Log.info "x"; l2)`, was one; a sink is now refused
      before, by the defect clause below. It is the pessimistic side: a holder that only reads the
      value it keeps across the switch point marks the handle too, and a fiber, which no
      synchronous call runs, is revoked as well (`cells.mjs`' `marked.*`).
    - **A defect** (#2605). A throw stops the code between an in-place write of a cell's contents
      and its store-back (`Ref.update`'s function), and plain code would have left the old
      contents there; code that runs after the throw then reads the cell: `Task.onDefect`'s and a
      scheduler's hook (`Task.scheduler`, `Task.schedulerWith`; `boundary.md` §9.8.10 (c)), the
      teardown's drains with `Task.onTurn`'s hook and the cleanups of each fiber it cancels
      (`Task.bracket`'s release, `Task.onExit`'s and `Task.defer`'s handler, `Task.start`'s
      report; §9.8.14), and the sink of `Log.setSink`, which any of that code runs where it logs.
      So such a function runs at every point, not only at a switch point: it is neither a writer
      nor a reader, and what it reaches of its captures escapes where it is handed (item 8), also
      where the holder runs it within the call, so no write of their contents in place is
      accepted after; a closure that is a writer or a reader already, and a function value whose
      captures the frame cannot name (`defectUse`), are refused there. The contract says it:
      `Fn.defect` (`defect` in the dump), set on those parameters of those core declarations,
      named directly as `shortCircuits` names `Basics.and` (`defectHookParams`), and on the
      frame's own function parameter that meets a use with it (`flowOwn`), so a helper that hands
      its parameter on has it too; two contracts join it by or. It is the pessimistic side: a sink
      that reads a cell refuses every later write of the cell in place, defect or not (BP's
      `sink` family; the lane's reviewer found a hook that logs and so runs a sink reader at the
      throw) (`cells.mjs`' `defect.*`; `run/CellDefectHookLive`, `run/CellSinkReadsLive`).
      *Added 2026-11-24 (blind round CJ):* the list names no `Js.catchIf` handler or `Js.finally`
      cleanup, though a platform can run user code inside either, after a write in place and before
      its store-back; it needs none: a function handed to JavaScript meets the default use, so a
      closure that writes a captured cell's contents and reaches `Js.catchIf` or `Js.finally` through
      a platform's helper goes where the walk does not follow it, and its write is refused (item 11,
      *any other holder*, `call`), and a cleanup that captured the cell beside a body that writes it
      is a second name of the handle at the one call (item 11, the apart-arguments rule, `disjoint`).
      CJ's probe platform, with a helper over each, found every such writer refused.
      *Amended 2026-11-22 (#2609): what code a defect runs reaches runs there too.* Before, the bit
      stopped at one hop. A helper that wraps its parameter in a closure and hands the closure to a
      hook (`install f = Task.onDefect λ⊤ → f ⊤`) left the parameter without the bit: the closure's
      use of its capture is the closure's own contract, which says nothing of a defect. Its caller
      registered the hook's reader as a reader, and the write in place was accepted. Now a use
      carries the bit to what it reaches (`Use.defect_above`): each function that a function a
      defect can run captured meets its use with the bit (`innerUse`), also where the holder loses
      it (`flowCode`'s default use). So the frame's own parameter gets it (`flowOwn`), and a closure
      it reaches is neither a writer nor a reader (`defectUse`), at any depth. Three other ways reach
      such code without a use of the function:
      (a) A function that hands one of its own function parameters to code a defect runs (its
      contract has `defect` there: `Task.onDefect`, a helper over it, a partial application of
      `Task.bracket`) is judged only where it is called, as one with `flag_p` on a parameter is: as
      a value it is refused (`paramsDefect`). A holder that does not know it (a fold over
      `[ Task.onDefect ]`, a parameter `hr` called as `hr f`, a record's field, an `if` that joins it
      with a lambda, a cell, a list pattern; blind round BT found the last four, with `Log.setSink` in
      a record) would hand it functions that the frame registered as writers or readers. So a function that the walk loses never reaches a hook
      through a callee that the walk does not know.
      (b) Code a defect runs that captured a value whose type can hold a function below it: the
      frame cannot say which of its own function parameters are in there. A field, a list's
      element, a cell's contents, a `Dict`'s value or a type variable can hold one lost into it
      or captured by a closure the frame put there (`b = { h = λ⊤ → f ⊤ }`; the lane's reviewer
      found the second), so each of them that the frame uses gets the bit where the contract is
      built (`defect_data`); an opaque value (`Js.Value`) can hold only one the frame lost
      (`Js.from f`), so each of them that it loses does. Either order of the two. What such a
      capture holds of the frame's closures and cells escapes where it is handed, as before
      (`capHeld`).
      (c) Code that core runs at a stop that a defect causes: `Task.onSchedulerIdle`'s and
      `onSchedulerCount`'s function and `stopScheduler`'s `done`, which run where a fiber ends,
      in the teardown too; `Task.onShutdown`'s function and `shutdown`'s `done`, since code a
      defect runs can call `shutdown`; `Task.chainDefect`'s hook; and `Log.withSink`'s sink, which
      stays in the fiber's slot until the finaliser that `withLogContext` pushed runs, so a cleanup
      pushed inside its body logs to it in the teardown (`defectHookParams`).
      It is the pessimistic side: a helper that uses its function parameter and hands a hook a
      closure over a record of functions marks that parameter even where the record never holds
      it, a function parameter read out of a tuple or a record parameter is refused where it is
      handed to a hook (no root names it), and a hook installer is refused as a value even where
      its holder calls it with a function that is neither a writer nor a reader (`cells.mjs`'
      `reach.*`; `run/CellDefectReach` and its live twin).
      A fiber that is ready at the throw and not masked runs no code of its own in the teardown: the
      drain unwinds it before its next step (`deliverable`), so only its cleanups run, and those
      are hooks above. A fiber that is masked at the throw goes on running its masked code there
      (`halt` latches the interrupt only): (d).
      (d) *Amended 2026-11-23 (#2613): code that runs on after a throw elsewhere.* A page survives a
      defect, and the fiber that threw is the only one cut (`recover` sets its masks to 0). Two
      kinds of other fibers run program code after it. A fiber parked or ready inside a mask
      (`Task.uninterruptible`, `uninterruptibleMask`) goes on to its first suspension point with no
      mask: its timer or its wait wakes it, and `loop` delivers nothing while it is masked. And a
      throw under a scheduler of its own (`Task.withScheduler`) stops that scheduler alone
      (`stopScheduler`): its fibers and the fibers lent to it are cancelled with their children,
      and every other one runs on, a fiber `Task.spawnDetached` or `Task.spawnIn` started outside
      it among them. Either can be the frame's own fiber, or a fiber the frame registered as a
      writer or a reader: the loan rule holds only where a throw in one holder of a cell stops every
      other holder that reads the cell after. Blind round BS proved it on a page with a masked fiber
      and with a write under another scheduler; the lane found the frame itself parked in a mask,
      a caller that masks a function in which a writer fiber runs, and a detached reader of a write
      under another scheduler; the lane's reviewer a root scope listed under another scheduler, a
      reader started by `withScheduler`'s work, and code after `withScheduler` returns (each wholly
      accepted before, TRAP under `--sanitize-lists`). A
      contract says three more facts (`runs-on`, `hosts` and `forks` in the dump):
      - **`Contract.runs_on`**: a run of the body can park its own fiber masked or lent to a
        scheduler of its own. Set where the body calls `Task.uninterruptible`, `uninterruptibleMask`
        or `withScheduler` (named: `runsOnParams`), a callee with the bit, or code the walk does not
        know (a function value of no contract, a method of no contract: it can be one of them), or
        where a call runs within it (`runsWithin`) a function with the bit or one the walk does not
        know. JavaScript (a `foreign` with no words, `jsCode`) parks no fiber in a mask and lends
        none: only the functions it is handed count (`jsArgsRunOn`). A call of the frame's own
        function parameter, or one that runs it within, sets no bit: the caller judges what it hands
        there. `restore` is not named: it brings back the interruptibility of the code that entered
        its mask, so its work is masked only inside another mask, whose call has the bit already. A
        worded row's is false, unlike `switches`: only `core/Task.beni` touches a fiber's masks or
        its scheduler slot, it is walked, and every way in is one of the three or a body that calls
        one; a callee with no contract is code the walk does not know.
        *Amended 2026-11-24 (#2653):* or a body that reaches one through a JavaScript reference,
        which the walk does not follow: `Task.scope`, named (`runsOnBody`). Its close, and the
        scope's finaliser where the fiber running its function is cancelled, run the scope's
        deferred finalisers inside `uninterruptible` (`afterDeferred` applies `deferral`'s `run`,
        `runDeferred`), in the fiber that called `scope`. Before, `scope` had no bit, and a body
        that started a hosting fiber was accepted though the fiber parked masked at the close in a
        finaliser another fiber had deferred (code reader CR7's `deferscope`, TRAP under
        `--sanitize-lists`). A combinator's scope (`within`, `closeHeld`: `par`, `race`,
        `raceAll`, `timeout`, `forEach`, `raceOk`) has no deferred finalisers: `defer` takes a
        `Scope`, and only `scope` and `openRoot` answer one. `closeRoot` runs a root's in a fiber
        of its own (`deferRoots`, `cleanupFiber`), whose finalisers are `defer`'s handlers (row 9).
        It is the pessimistic side: every `Task.scope` is a call that can park the fiber masked,
        also where nothing defers on its scope. The list of every way in, checked against this
        sentence, is *The ways in, from the code*, below the table.
      - **`Fn.runs_on`**: the holder can run the function while its fiber is masked or lent:
        the work of the three, and the frame's own function parameter that meets a use with it
        (`flowOwn`, as `defect` is), so `bracket`'s acquire, `masked f = Task.uninterruptible f`,
        `Semaphore.withPermit` and a platform's handler under `withScheduler` carry it; a use below
        such a holder carries it too (`Use.runs_on_above`, `runsOnAt`).
      - **`Fn.forks`**: the holder only starts the function in a new fiber, which begins unmasked
        in the scheduler of the fiber that starts it, whose stop stops it, and hands it to nothing else:
        `Task.spawn`'s and `spawnDetached`'s work (worded, named: `Check.forksParam`; but on a page a
        masked ancestor keeps it running after a throw: *Descendants of a masked fiber*, #2638), a race's branches
        (`Task.race`'s two and `raceAll`'s first, walked, named: `forksParams`; `begin` runs each as a
        fiber of its own), and the frame's own function parameter whose every use is such a holder.
      - **`Contract.hosts`**: a writer or a reader of a cell the body made runs in another fiber, or
        a callee or a function the body runs within a call has the bit. The writer can throw while
        the body's own fiber is parked; where the fiber is masked, the body's code after the switch
        point runs on and reads the cell the writer left half-written. Where the body runs lent to
        another scheduler, the reader or writer it starts belongs to that scheduler, and the body's
        own throw, which the program's drain takes up to the body's first suspension point, does not
        stop it.
      - **`Fn.starts`** (*added 2026-11-23, #2622*): the holder starts the function in a new root
        fiber, unmasked, and hands it to nothing else: `Task.start`'s work (walked, named:
        `startsParams`). It is no `forks`: `fork` gives that fiber no slots, so it belongs to the
        program's scheduler wherever the caller runs, and a stop of the caller's scheduler does not
        stop it; a writer registered there would outlive a throw of a frame lent to another
        scheduler. Nothing masks or lends it either, so a hosting function may go there (*Up*).
      - **`Fn.kept_out`** (*added 2026-11-23, #2622*): the holder can hold the function past the
        call and run it where no call runs it within and nothing starts it (`startedAt` is false,
        `flowOwn`): the frame's own function parameter that meets such a use. `Io.run`'s `body`
        has none (a closure that `Task.start` starts calls it); a helper that puts a closure over
        its parameter in a list, a cell or an answer has it.
      - **Down.** A writer or a reader is registered only at a holder with `Fn.forks`, with no
        holder above it that the frame does not see run it within (`forkedAt`); at any other holder
        (a list, a record, unknown code, a wrapper a callee answers, `Task.par`, `Task.start`) it is no writer and
        shares what it captured, as before item 12, since a holder the walk does not follow can run
        it masked or under another scheduler. Nor is a function whose contract has `runs_on`, or
        that takes a function parameter (which can have it), one (`registerWriter`). A writer or a
        reader that meets a use with `runsOnAt` later is refused there.
        *Amended 2026-11-23 (#2622): a registration is a fact of its fork, not of the closure.* A
        closure registered at one fork meets every later holder by the same rule: at a holder that
        does not fork it, it is no writer there, so a write of a captured cell's contents is refused
        and a reader shares what it captured (`flowCode`, `captureCells`, `applyAt` ask `forkedAt`
        before `isWriter`). Before, a closure that was a writer or a reader already stayed one at
        every later holder: `Task.spawn rd` and then `stash rd`, a helper that puts `rd` in a list
        that a masked fiber runs, kept `r` unshared, and the frame's write of `r` in place that
        threw left the masked fiber reading it. Whether a holder forks reads the uses above it
        (`forkedAt`, `runsWithin`), and so does the judgment of a use; a judgment that `flow`
        memoises keys those facts (`FlowKey.up_within`: whether a call runs the use above within
        it; `FlowKey.started`, *Up*), so two uses of one holder under two chains that differ in
        them are two judgments.
      - **In the frame.** A call that can park the frame's own fiber masked or under another
        scheduler (`runs_on` above, a call of the frame's own function parameter, or one that runs
        it within) revokes every writer the frame has registered by then, and every reader where
        the call wrote something in place (a demand was made in it): a writer's throw while the
        frame is parked masked leaves its write in place for the frame's code after the call, and
        the frame's own throw under the other scheduler, in a write in place, leaves it for a reader
        outside (`revokeAt`, `Writer.revoked`, refused in `revokeWriters`). Evidence a call is
        handed (a `where` method) counts by its contract, as a callee does (`evidenceAt`). So
        does a run the runtime makes where markup renders, of a row's function or an event's
        handler (`runtimeCall`, `eventCall`): it notes what its contract says (`knownRuns`) and
        revokes as a call does (*amended 2026-12-07*, #2749; both runs are synchronous today, so
        no program reaches it).
        *Amended 2026-12-23 (#3108): a call runs a function within it where some run of it can be
        there.* A holder that runs the function within the call and also loses it or keeps it (an
        escape or an answer at its location) runs it in the frame's fiber all the same: `helper g
        = (g ⊤; Task.spawn g)`, `helper g = (g ⊤; g)`, a list a fiber runs, a function held in a
        record. The code read such a use as no run within the call (`runsWithin` is null where a
        holder loses or keeps the function, since it can also run it after the call), so `helper
        masker` revoked no writer, opened no window and set no `Contract.runs_on`, and a writer
        started before it was accepted. Now a contract says of each function parameter whether its
        owner can run it within the call (`Fn.within`, `runWithin`: its body calls it, or hands it
        to a holder that runs it within, each holder on the way running it within its own call; a
        function it only runs in a fiber it starts, or does nothing with, is not), and these
        facts are read where some run can be within the call (`ranWithin`: at each holder on the
        way, one that loses or keeps the function counts where its `Fn.within` says so): a
        function with `runs_on`, `hosts` or `hosts_forked` there counts at the call
        (`flowCode`), and so do code the walk does not know (`flowUnknown`, and `defaultParams`
        where a function the walk knows calls its own function parameter or hands it to a holder that
        runs it within, `Fn.within`) and
        the frame's own function parameter (`flowDraft`: `noteRunsOnWithin`, the window's
        `runs_on` and `after_call`). A closure such a holder loses or keeps runs within the call
        too, and so do what it captured and the functions it is handed: the `top` use under which
        `flowCode` flows them says so (`Use.ran_within`, `Use.run_within`), as in `callSpawn λ⊤ →
        masker ⊤`. `runsWithin` keeps every other reading: what a holder
        starts, keeps out of sight or registers as a writer, and the order of its runs (§13 item
        11). `flow` memoises the new fact of the use above (`FlowKey.up_ran`), and a block is
        version 12 (§7.1). No program on a shipped platform reached the hole: a writer the call
        does not revoke makes the frame host, and every entry refuses a hosting function (#2695),
        while on Node the writer's throw ends the process; the contract was wrong all the same
        (`ownership/RunsWithinKept`, `run/CellRunsWithinKept` and its live twin,
        `bench/ownership-sweeps/runs-within-kept.mjs`). It is the pessimistic side: a helper that
        runs the function only in a fiber it starts, and also within a call of its own body on a
        path the run does not take, says `within`. #3108 asked the other half: after #3097, the
        walk of the `Err` runs of `Http.Server.open` gives `listenWith` a `Contract.runs_on`
        that the walk of the whole body does not. That bit is the pessimistic rule for held
        functions (`flowDraft` with `unknown`, row 1): a function held in a value that a call runs
        within it is code the walk does not know there, and the `Err` runs do nothing with
        `handler` and `upgrade`, whose location then neither escapes nor answers, so the walk reads
        them as run within `open`'s call. In the whole body both escape into the fiber that `serve`
        runs, which runs them only in fibers of its own, so the call runs neither within it, and no
        bit is right there. A walk of fewer runs reads less escape and so more runs within: the
        bit is a precision cost of the arm, and #3093 lists it.
      - **After such a call** (`runs_on_window`). The fiber does not leave the mask or the other
        scheduler where the call returns: an interrupt latched in a mask is delivered at the next
        suspension point after it, and a fiber that parked inside `withScheduler`'s work resumes on
        that scheduler's drain and goes on there after `putBack` to its next suspension point, where
        a throw stops that scheduler alone. So every later call of the body is such a call too (its
        writers are revoked, and its readers where it writes in place), and a call of a function with
        `hosts` there is refused (`hostsCall`). To the end of the body: the next suspension point is
        not followed. A body that returns there has `runs_on` for its caller.
        *Amended 2026-11-23 (#2622):* the frame's own function parameter that the body calls there,
        or that a call there runs within, runs there too: its draft has `Fn.runs_on` (`callParam`,
        `flowOwn`), so the caller refuses a hosting function and a writer or a reader handed there
        (*Up*, *Down*). Only where a call the body knows opened the window (its callee, or a
        function run within it, has the bit, or is code the walk does not know:
        `runs_on_window_known`); a window that only a call of the frame's own function parameter
        opened is the caller's to judge, and the caller sees the two functions at one call: a call
        that runs within it both a function that can park the fiber masked or lent and a hosting
        function is refused, in either order (`noteRunsOnWithin`, `hostsWithin`), since the callee
        can run the second in the window the first opens. Before, only a known function with
        `hosts` was refused there: a helper `lendThen s g = (Task.withScheduler s λ⊤ → …; g ⊤)`
        handed `detachedThenThrow`, or `twoCalls f g = (f ⊤; g ⊤)` handed a function that lends
        the fiber to `s` and `detachedThenThrow`, ran it on the other scheduler's drain, whose
        throw stopped that scheduler alone while the detached reader read on (TRAP under
        `--sanitize-lists`). It is the pessimistic side: a call that runs within it a hosting
        function and the frame's own function parameter is refused even where the callee runs the
        parameter after the other.
        Two more ways in (the lane's reviewer, each wholly accepted on the base and TRAP): a function
        run within a call that runs what its holder hands it (`List.foldl fs ⊤ λh _ → h ⊤` over a
        list of functions: the holder hands a function in the default state, `defaultParams`) runs
        code the walk does not know there, so the call can park the fiber masked or lend it, as a
        function value of no contract run there can (`flowUnknown`): it revokes the frame's writers
        and readers, opens the window, and a helper over it has `Contract.runs_on`. And a closure
        that runs one of its function parameters or captures after a call of another opened a
        window it could not judge publishes `Fn.after_call` for the second; where a fork or a start
        starts the closure, so no call of the frame runs both within it, the holder refuses a hosting
        second function wherever another one the closure runs can park the fiber masked or lend it
        (one it is handed, the frame's own function parameter, code the walk does not know, a known
        one with `runs_on`; `siblingRunsOn`, in `startedAt`): `Task.spawn λ⊤ → (lend ⊤; h ⊤)`.
        It is the pessimistic side: what a callee hands a function parameter is code the walk does
        not know for the caller, also a closure the callee made, so `ownParam apply` with `ownParam h
        = h λ⊤ → …` opens the window in the caller (`run/CellClosureWritesLive`'s `spawned`, called
        after it in `main`, is refused there); and a fiber that runs a captured function and then a
        captured hosting one is refused wherever the first can lend, also where the fiber runs the
        second first.
        *Amended 2026-11-24 (#2653):* the code did not refuse the second order. A closure that
        runs its captured or handed hosting function first gives it no `after_call`, and
        `startedAt` asked `siblingRunsOn` only for a function with the bit: `Task.spawn λ⊤ → (h ⊤;
        k 1)` with `h` a function that forks `hosting` and `k` one that masks, as two captures, two
        local lambdas or two parameters of a helper `go2 h k`, was wholly accepted, and the fiber
        parked masked while the hosting fiber, its child, outlived the writer's throw (code reader
        CR7's `capfirst`, `capfirstlam`, `capfirstparam`, TRAP under `--sanitize-lists`). Now a
        function the closure runs before a sibling with `after_call` (the call of the first opened
        the window the sibling runs in) is judged by the sibling as well: where that one can park the
        fiber masked or lend it, the first is not started so (`siblingRunsOn` with `after_only`).
        In `go2`, the inner use of `h` is then not started, `h`'s draft gets `kept_out`, and the
        caller refuses `forker` there (*Up*). And a sibling with code can park the fiber masked or
        lend it where its contract has `runs_on`, and also where it runs one of its own function
        parameters or a capture that can (`valRunsOn`, to a depth of 16): the lane's reviewer
        found `k = λn → g n` over the helper's own function parameter `g`, which a call of a
        capture gives no bit, wholly accepted in either order and TRAP (`wrapOwn`). It is the
        pessimistic side: such a helper is refused even where its caller hands `g` a function that
        never masks.
        *Amended 2026-11-24 (#2674): the rule, whatever the way in.* **A hosting function that a
        started closure runs is started so only where nothing else that the closure runs or loses,
        at any depth, can park the fiber masked or lend it: its own body, its captures and
        parameters, and what it hands them to, in any order and through any call.** At each holder
        on the way from the start to the hosting function (`started_above`), the holder's own body
        (its `Contract.runs_on`) and every other function it runs or loses (`siblingRunsOn`, each
        read by `valRunsOn`) are judged, and no order of the two is read. Before, the sibling was
        judged only where the closure's contract said that one of the two ran after a call it could
        not judge (`Fn.after_call`, the #2653 test above), and that fact is of the closure's own
        calls: a callee the closure hands both to runs them in its own order, and its `after_call`
        does not reach the closure's contract (`flowOwn` keeps the callee's order for nobody).
        `Task.spawn λ⊤ → twoCalls h k`, with `twoCalls f g = (f ⊤; g 1)` and `h` a function that
        forks `hosting`, `k` one that masks, was wholly accepted, as were the order of the
        parameters reversed, the call inside a closure the fiber runs, and a helper `go2 h k` that
        starts it (code reader CR8's `twocap`, `twocaprev`, `twocapdeep`, `twocapparam`, TRAP under
        `--sanitize-lists`); and so were three functions handed to one helper, two run in a
        `List.map` and two in the arms of a fold, and the helper of another module (`run/CellStartedPair`
        and its live twin). Each holder is read once for each use below it, and a function value's
        answer is read through every contract it reaches, so a callee, a module boundary or a
        wrapper closure changes nothing. `Fn.after_call` is still published, and no start reads it.
        It is the pessimistic side: a started closure that runs a hosting function and only loses
        another that can mask (to a fork, a list, a cell) is refused, also where nothing runs that
        one in the closure's fiber.
        **A function value that holds no cell is code the walk does not know.** A part of
        top-level data whose layout has no cell (`( masker, 0 )`, `Just masker`, a constructor's
        field) reads as a value of no cell (`v_none`), and `flow`, `valRunsOn` and `jsArgsRunOn`
        took it for no function at all: handed with a function that forks a hosting fiber to one
        call that runs both (`twoCalls forker g`, `g` out of `case cfg of ( g, _ )`), or beside it
        in a started closure, the masker was never seen, and the program was wholly accepted and
        trapped (the lane's adversarial reviewer, nine shapes, the same on the base). Now a
        top-level value whose place can hold a function below it (`Place.holds`: a closure, a type
        variable, an opaque value) and whose layout holds no cell reads as `outside`, no claim, as
        a part of a local construction of a function does: run within a call it notes `runs_on`
        there as a value of no code does (`flowUnknown`, row 6), handed to JavaScript too
        (`jsArgsRunOn`), and as a sibling it can (`valRunsOn`). A value of no cell (`v_none`)
        stays no function: a constructor used as a function is one, and it neither masks nor
        lends. The same reading closed a hole of lists: a top-level value with no parameters whose
        value is a function (`ctor = Pt`, `again = ctor`) read as no value at all, so a helper that
        runs it on a list (`(apply [] k Lib.ctor).a`) answered nothing of the list, and a push of
        `k` after it was accepted, which in place changed the answer read after
        (`run/TopValueFunctionHandedLive`: `1,2 1,2` where the plain build prints `1,2 1`). As
        code of no claim, the helper hands it the list, which escapes (§5 test 3). It is the
        pessimistic side: a top-level tuple of functions that never mask, run within a call
        beside a hosting function, is refused, and a top-level value that holds a function (a
        decoder, `Sub.none`) answers `outside` where a function of it is read.
        *Amended 2026-11-26 (#2696): a call reads the run's contract, never the value's.* A call
        whose callee is a top-level value whose body computes a function (`later = if True then
        masker else noop`, a `case`, a block, a pipe, a call's answer such as `wrap masker` or
        `Maybe.withDefault`, a value of another module) read that value's contract, whose arity
        is 0, as the contract of the run: it has no `runs_on`, no `switches`, no `hosts`, and the
        call set none of them. So `Task.spawn hosting` and then `later ⊤` in one fiber was wholly
        accepted, and so was the call in a tuple, in a `List.map` callback, in a helper (whose
        contract then had no `runs_on` for any caller, of any module), and with a lend for the
        mask (blind round CN's `topValueMask`, `topValueLend`, `topValueHelper`,
        `topValueModule`: DIFF or TRAP under the oracle). Now a call whose callee's contract does
        not take the call's arguments (`own_params` is not the count of the arguments) is a
        call of the callee's value, read as any other function value is (`call`): code the walk
        does not know where the value has no code, so the call can park the fiber masked or
        lent, switch, and keep what it is handed (rows 3 and 8). A value that is a lambda, a
        partial application or an alias was read as the function already. It is the
        pessimistic side: such a call is refused after a start of a hosting fiber, and inside a
        window, also where the value never masks (`run/CellTopValueCall` and its live twin).
      - **Up.** A function whose contract has `hosts` is refused where it meets a use with
        `runsOnAt`, the default, or a holder that loses it and does not fork it: any of them can run
        it masked.
        *Amended 2026-11-23 (#2622):* and wherever no call of the frame runs it within (`runsWithin`
        is null) and nothing starts it in a fiber of its own that nothing masks or lends
        (`startedAt`): a holder that forks it (`forkedAt`) or starts it (`Fn.starts`, the same
        chain condition) starts it so; the default does so only where the holder that lost it
        forks or starts it (`Use.started_above`); a holder that answers it (`flag_a`: a wrapper
        `λx → f x` it answers runs `f` where the frame calls the wrapper, which can be inside a
        mask or under another scheduler) or has `Fn.kept_out` does not; nor does a closure that
        runs it within its own run unless that closure is so started and has no `runs_on` (it
        enters no mask and no other scheduler anywhere in its body: the fiber stays there after
        such a call, up to its next suspension point); any other holder that keeps it (`flag_e`
        with no `kept_out`) lets it go only where it is started. So the rule covers a holder
        below one that loses it, keeps it or is the default. Before, the rule read only the
        holder's own level: `Task.uninterruptible (wrap hosting)` was accepted, since at `wrap`
        the function was kept and its answer reached the mask as a value of no code
        (`flowUnknown`), which says nothing of `hosts`; and a helper that put `λ⊤ → g ⊤` in a list
        a masked fiber ran, or in a cell, published `g` as called and kept, which the caller read
        as run within (each TRAP under `--sanitize-lists`). A hosting function reaches a value of
        no code, data, a call's answer or a cell only through such a holder, so the rule at the
        holder covers them. It is the pessimistic side: `Task.spawn (wrap hosting)` is refused at
        `wrap`, though the wrapper is only forked after.
        *Amended 2026-11-26 (#2695): every function value, the entry's too.* `flowCode` applies
        the rule (`judgeUp`) wherever a known function meets a use, and `entryCall` now hands each
        function of an entry's record to `flowCode` at the default use (§6.13), since the runtime
        runs it on the fiber that calls into it (*The ways in, from the code*, item 12). Before,
        `entryCall` gave it only its captures and parameters, and an `update` that forked a
        hosting fiber was wholly accepted.
      - **Descendants of a masked fiber** (*added 2026-11-23, #2638*). A third kind of fiber runs
        program code after a throw elsewhere, beside a masked fiber and a fiber under another
        scheduler: a fiber that a fork started (`Task.spawn`, `spawnDetached`, a race's branch,
        `timeout`), while an ancestor of it is masked and parked. On a page the defect stop does not
        reach it: its cancellation waits for the masked ancestor (blind round CA: 142 pages, each
        wholly accepted before and TRAP under `--sanitize-lists`; `runtime-proof` with no cells).
        So `Fn.forks`' "whose stop stops it" holds only where no ancestor of the new fiber is masked or
        lent while the fiber lives, and that is decided where the ancestor is at the throw, not where
        the fork is made: `Task.spawn hosting` and then `Task.uninterruptible λ⊤ → Task.sleep …` in
        the same fiber traps too (`maskLater`). The rule (`Contract.hosts_forked`, `hosts-forked` in
        the dump): a hosting function that a holder starts in a fiber of its own (*Up* accepts it
        there, `startedAt`) makes the frame hosting (`noteHostsForked`), so *Up* judges the frame
        where it is handed on (`Task.uninterruptible λ⊤ → Task.join (Task.spawn hosting)` is refused at
        the mask, as `hosting` run within is), and from there to the end of the body every call that
        can park the fiber masked or lent is refused (`noteRunsOn`, `forked_refusal`), whatever
        the callee (*amended 2026-11-24*: the exemption of the runtime's `send` is removed; below).
        The contract says it, and a call of a callee with the
        bit, or one that runs within it a function with it, does the same in the caller
        (`noteHostsForked`): its own later masks are refused, a function that can mask or lend run
        within the same call is refused beside it (`hostsWithin`), and so up the chain of callers. A
        reader or a writer the frame registers needs no more: a mask of the frame's own fiber after
        it revokes it (*In the frame*), and the frame's caller sees the frame's `hosts`. It is the
        pessimistic side: `Task.start`'s root fiber and `spawnDetached`'s fiber have no masked
        ancestor and are judged the same way, a callee that masks before it forks a hosting function
        is refused as one that masks after, and a race or a timeout whose walked body masks is
        refused where it starts a hosting function (`cells.mjs`' `runon.frame.maskChild`,
        `maskLater`, `raceHost`, `timeoutHost`).
        *Amended 2026-11-24 (#2653): no `send` is exempt, and a callee's `hosts` counts.* (1) The
        exemption of "the runtime's `send`" was decided by the type of the parameter or capture
        called (the platform's `sender` alias, `Cmd.Send`), which any function can have: a local
        annotated `msk : Cmd.Send Int` bound to a function that masks, a helper `asSend g = g`, or
        a parameter of that type that the caller hands such a function was called after a hosting
        fork with no refusal (CR7's `sendlocal`, `sendasp`, `sendparam`, TRAP). The frame cannot
        tell the runtime's `send` from another function of the type, so no callee is exempt: the
        call of such a parameter or capture after the start is refused as any other is. Nothing the
        runtime hands is lost by it: the runtime hands its `send` (`Hosted.withSend`'s `λmsg →
        …`) only to a body the platform loses (`host`: `Cmd.perform`, `keyed`, `afterRender`,
        `Sub.listen`), and a body that started a hosting fiber, directly or in a closure it forks
        or starts, hosts (`noteHostsForked`), which *Up* refuses at that loss: a body that forks
        `hosting` and then calls `send Done` was refused at `Cmd.perform` before, and is now. So the
        text and the code now agree: blind round CF found `send Done` after such a fork refused
        with this refusal (`mk.mPlain.live`), where the text excepted it; its parameter was typed
        `Msg → ⊤`, so the type-keyed exemption never applied, and now none does.
        `callParam`'s `sender` is another rule (§6 rule 11: a message is given up, so its cells
        must be the sender's own), stricter, and keeps the word. (2) A callee, or a function run
        within a call, with `hosts` (not `hosts_forked`) started its writers and readers as fibers
        of the frame's own fiber, which outlive the call, as a fork's do: a helper that makes a
        cell, forks a writer and a reader of it and returns, and then a mask in the caller, left
        the reader running after the writer threw (the lane's `p_hosts2mask`, wholly accepted
        before, TRAP). "The frame's caller sees the frame's `hosts`" said only that `hostsCall`
        refuses it inside a window. Now `hostsCall` makes the frame `hosts_forked` too, so a later
        mask or lend is refused (`forked_refusal`) and the caller's caller sees the bit; that
        covers a hosting function run within a call of JavaScript (`jsArgsRunOn`: code reader
        CR7's U1), hosting evidence and a hosting method. It is the pessimistic side: a call of a
        hosting function that joined every fiber it started is judged as one whose fibers run on
        (`run/CellScopeCloseLive`'s `joinedThenMask`: `hosting ⊤` and then a mask), and
        `Task.scope λsc → hosting ⊤` is refused at `scope` (`scopeHost`); `run/CellRunsOn`,
        `CellRunsOnHeld` and `CellParkedOutside`, whose `main` called a hosting shape and then one
        that masks, now run each shape in a fiber of its own (`cells.mjs`'
        `runon.frame.hostThenMask`, `scopeHost`; `run/CellScopeClose`, `browser/inline/CellSendTyped`
        and their live twins).
      - **The ways in** (*added 2026-11-23, #2633*). Each fix of (d) closed the holes at the ways in
        that its readers had found, and the next reader found another way (code reader CR6: `where`
        evidence, and the frame's own function parameter beside a function that lends). So every way
        a function value enters or leaves a frame is listed here against the four rules, each cell
        with the code that answers it and a `cells.mjs` page that proves it (`runon.frame.<shape>`;
        REFUSED where the live twin traps without the rule, SAME where the program is safe). *Down*:
        a writer or a reader is registered only at a fork (`forkedAt`). *Up*: a hosting function
        runs only within a call of the frame or started in a fiber of its own. *In the frame*: a call
        that can park the fiber masked or lent revokes the writers and notes `runs_on`. *After*: the
        window to the end of the body, and what the frame's own function parameter publishes.

        | Way in or out | *Down* | *Up* | *In the frame* | *After* |
        |---|---|---|---|---|
        | 1. The frame's own function parameter, and a closure's capture (a parameter of its contract) | the caller registers, by the facts the draft publishes (`flowOwn`: `lost`, `not_forks`, `defect`) | the caller judges, by `runs_on`, `kept_out`, `after_call` (`flowOwn`, `callParam`); **#2653**, **#2674**: one a started closure runs beside any other function it runs or loses that can mask or lend, in either order and through any call, is not started so (`siblingRunsOn`, `valRunsOn`; `capFirst`, `capFirstLam`, `capFirstParam`, `wrapOwn`, `twoCap`, `twoCapRev`, `twoCapDeep`, `twoCapParam`, `threeCap`, `mapCap`, `foldCap`, `listCap`, `modCap`, `topTup`, `topMaybe`) | a call of it, or one that runs it within, notes `runs_on` with no contract (`call`, `flowOwn`); **#2653**: after a start of a hosting function it is refused, whatever its type (no `send` is exempt: `sendLocal`, `sendAsp`, `sendParam`) | `runs_on` where a known window is open (`callParam`, `flowOwn`), `after_call` where only its own parameter's call opened it; **new**: `runs_on` where one call runs within it the parameter and a function that can park the fiber masked or lent, in either order (`within_known_calls`, `within_own`; `midLend`, `midNest`, `midRunner`) |
        | 2. A function the frame makes or names: a lambda, a partial application (a lambda the parser makes), a reference to a declaration of this or another module, a local function, a join of them | `flowCode`: `forkedAt` before `isWriter`, `registerWriter` | `flowCode`: `hosts` with `runsOnAt`, or no `runsWithin` and no `startedAt` (`partHost`, `partLend`, `partArg`, `aliasHost`) | `flowCode`: run within a call, its `runs_on` and `hosts` count at the call (`noteRunsOnWithin`, `hostsWithin`) | the pair at one call is refused (`within_runs_on_calls`, `within_hosts_calls`) |
        | 3. A call of a declaration, a closure or a reference, of this or another module (`declContract` reads the same `Contract`, every `Fn` fact; **#2696**: a callee whose contract does not take the call's arguments, a top-level value that computes a function, is a call of its value: row 8, `topIf`…`topLend` of `run/CellTopValueCall`) | `applyAt`: a closure the callee loses registers only where it forks | the callee's `hosts`: `hostsCall` (refused in a window) | the callee's `runs_on`: `noteRunsOn`, `revokeAt` | `runs_on_window`, `runs_on_window_known`; **#2653**: after a callee with `hosts`, whose fibers outlive the call, no call that can mask or lend (`hostsCall` sets `hosts_forked`; `hostThenMask`) |
        | 4. A method call (`methodCall`) | none: its target is a declaration or code the compiler derives | a declaration: as 3; derived code: its effect through `termsInfo`, run within (`evidenceAt`, `hostsCall`) | a declaration: as 3; derived code: its `runs_on` (`evidenceAt`); a field, or a target the table does not name: unknown code, `noteRunsOn` | as 3; on the frame's own evidence (`.param`) it is a read, with no fact: the binding judges it (row 5) |
        | 5. `where` evidence, bound at a call or a reference (`evidence`; another module's method by `Mod.edgeEffect`) | none: evidence is a declaration, never a closure of the frame | **new**: hosting evidence is refused at the binding unless the callee is code the compiler derives, which runs it within (`evidenceAt`; `evMask`, `evAfter`, `evLend`, `evTwice`, `evRef`, `evKeep`, `evMod`, `evModKeep`) | `runs_on` evidence: `noteRunsOn` and `revokeAt` at the binding, before the arguments flow (`evidenceAt`) | that window refuses the callee's `hosts` and a hosting argument at the call, and gives the frame's own parameter there `runs_on` (`evWriter`) |
        | 6. Data and constructors (a record, a tuple, a list, a `Maybe`, a `Dict`) and cells (`Ref.make`, `Ref.set`) | `mention`, `flowTop`: no fork, so no writer (`stashRead`, `stashWrite`, `dataRead`, `boxRead`) | the default use: refused (`maybeHost`, `cellHost`) | read back, a value of no code: a call of it `noteRunsOn` (`call`), run within a call `flowUnknown` | as 3 |
        | 7. A call's answer | the holder answers it (`flag_a`, `answersFn`): no fork (`wrapRead`) | `startedAt` is false at `answersFn` (`ansHost`, `ansIf`, `wrapHost*`) | in the caller a value of no code, as 6 | as 3 |
        | 8. Code the walk does not know: a value of no code, a function handed what its holder hands (`defaultParams`), JavaScript (`jsCode`), markup and the runtime | `flowTop`: no fork | the default use: refused (`ownCallHost`, `evArg`); **#2695**: the functions of an entry's record too, which the runtime runs on the fiber that calls into it (`entryCall` hands each to `flowCode`, `Use.entry`; `updStart`, `updMask`, `updLend`, `updChild`, `updPlain`, `updHelper`, `updMod`, `updWhere`, `updMethod`, `viewHost`, `initHost`, and a write of a captured cell's contents: `capUpd`, `capUpdHelper`, `capView`) | `noteRunsOn` (`call`), `noteRunsOnWithin` (`flowUnknown`, `defaultParams`, `jsArgsRunOn`) | as 3 |
        | 9. Core's holders: `spawn`, `spawnDetached`, races (`Fn.forks`), `start` (`Fn.starts`), masks and `withScheduler` (`Fn.runs_on`), hooks (`Fn.defect`), and every other walked parameter (`bracket`, `onExit`, `defer`, `par`, `forEach`, `timeout`, `restore`) | `forkedAt` (`Check.forksParam`, `forksParams`) | `startedAt` (`startsParams`); a walked contract says `lost`, `kept_out` or `runs_on` (`hookBracket`, `hookExit`, `hookDefer`, `hookDefect`, `parHost`, `forEachHost`, `restoreHost`); **new**: a start makes the frame hosting (`noteHostsForked`; `maskChild`, `maskRace`, `maskSpawner`) | `runsOnParams`, and the walked contracts; **#2653**: `Task.scope`, whose close runs the scope's deferred finalisers masked through a JavaScript reference (`runsOnBody`; `deferScope`, `scopeHost`) | **new**: no call that can mask or lend after a start of a hosting function (`hosts_forked`; `maskLater`) |

        The cells marked **new** were the holes (row 9's are *Descendants of a masked fiber*, above). *Row 5, Up*: before, `evidenceAt` only called
        `hostsCall` for hosting evidence, which refuses only in a window already open, and in the
        callee a dispatch site on its evidence parameter is a read, with no fact: no contract said
        what the callee does with its evidence, so `maskRun x = Task.uninterruptible λ⊤ → x.go`,
        `keep x = λ⊤ → x.go` and a helper that hands it on ran a hosting method masked or lent with
        no refusal. Evidence meets the default use: no contract follows it. It is the pessimistic
        side: `callIt H` with `callIt x = x.go` and a hosting `go` is refused, though `callIt` runs it
        within. *Row 1, After*: the frame's own parameter `h` that a callee runs after a function
        that lends the fiber, both handed at one call (`twoCalls (λ⊤ → Task.withScheduler s …) h`),
        published nothing, since the callee cannot judge the pair (its `after_call` on `h`) and the
        frame's caller sees `h` alone. The frame sees both: it notes the pair as it notes a hosting
        function beside one that lends (`within_runs_on_calls`), and gives `h` `runs_on`, also where
        the other function is code the walk does not know, a list of them, or a function the callee
        hands to another (`midRunner`: `defaultParams`). It is the pessimistic side, in either order,
        as the pair is: `twoCalls h (λ⊤ → Task.withScheduler s …)` marks `h` too.
        *Amended 2026-11-27 (#2712, code readers CR14 and CR15): each way closes by its own rule.*
        Two cells of the table were closed only by another rule, the default use that a hosting
        function meets on its way into a value. *Row 4, Up*: a field called as a method whose
        function is beni code is applied with that function's contract (`fieldCall`), and that
        contract's `hosts` and `hosts_forked` are read as at any call of known code (`knownRuns`);
        so is a function the markup runtime runs where it renders (a `For` row, `runtimeCall`) and a
        handler read at its event (`eventCall`), and a call there of the frame's own function
        parameter notes `runs_on` with no contract, as row 1's call does. Before, only `noteRunsOn`
        ran there (CR15's U1; `check/bad/inline/HostingFunctionInField`, deleted with the rule by #3341). *Row 5, Up*: evidence
        with no fact (a method bound to a value, `pub go = hostGo`; a declaration of a module the
        table does not name; a derived method with no published fact; a row past the budget) is
        code that can host: every fallback of `Mod.edgeEffect` says `hosts`, so `evidenceAt` refuses
        it as hosting evidence by its own rule (CR14's U3;
        `check/bad/inline/HostingEvidenceBoundToValue`, kept by #3341 for its one refusal left, evidence with no fact, and deleted by #3437, since `pub go = hostGo` names its answer). Code with no fact can also park its fiber
        masked or lent, so each such fallback says `runs_on` too, but two: a derived method with no
        published fact, and a derived row past the budget (`Mod.rowInfo`), say `hosts` and not
        `runs_on`. A derived method calls only the well-known
        `eq` and `compare` of its parts, and neither may suspend (`transparent-effects-proposal.md`,
        the decisions at its head), so it cannot park a fiber. With `runs_on` there, each comparison of two values of a
        type whose module published no fact (a platform module past a limit) was refused, also
        `Red < Green` (the review of #2743, which asked for the bit).
      - **The ways in, from the code** (*added 2026-11-24, #2653*). The table lists the ways a
        function value enters a frame; this list is every place in `core/` and the platforms'
        runtimes where the runtime parks the calling fiber masked or lends it, or runs a function
        it holds, each with the row that answers it. It was made from the code, by kind:
        `uninterruptible`, `uninterruptibleMask`, `restore`, every write of a fiber's `masks` or
        its scheduler slot, every `withScheduler`, `spawnIn` and scheduler hook, every `Js.apply`
        of a function the runtime stored, every finaliser list, every hook registry and every user
        of `within`. A site the walk does not see from the calling frame is marked **unseen**.
        1. *Masks a call enters*: `uninterruptible` (`mask`, `unmask`), `uninterruptibleMask`
           (`endMask`), `withScheduler` (`lend`, `putBack`, `unlend`): `runsOnParams`, row 9. Core's
           walked callers: `defer` on a closed scope, `bracket`'s acquire and release, `onExit`'s
           handler, `Semaphore.withPermits` and `tryWithPermits` (`uninterruptibleMask`, `restore`); the platforms'
           `cloudflare` `Worker.serve` and `Worker/Object.begin` (`withScheduler`), `browser`
           `Worker.cancel` and `close`: each a walked body that calls one, so its contract has
           `runs_on` (row 3), and its function parameters `Fn.runs_on` (row 1).
        2. *Masks lowered or reset*: `restore` and `remask` (to the depth of the mask they came
           from, never deeper: no row), `recover`, `failed`, `failedS` and `teardown` (to 0, for a
           fiber the defect stops: no mask). No other code writes `masks`.
        3. *Scheduler slots*: `withScheduler` lends the calling fiber (item 1); `fork` and `begin`
           copy the parent's slots into a new fiber, which belongs to the scheduler the parent runs
           under (`Fn.forks`, `Fn.starts`, row 9); `cleanupFiber` sets the scheduler of a new fiber
           of its own; `withSlotsOf` clears it for the teardown's fiber; `withClock`,
           `withLogContext`, `inLogContext` (with `putSlots`), `beginUpdate` and `restoreSlots`
           copy the slots with one other field and put the old ones back: none lends the caller.
        4. **unseen** *A mask reached through JavaScript*: `afterDeferred` applies `deferral`'s
           `run`, `runDeferred`, which runs a scope's deferred finalisers inside `uninterruptible`
           in the calling fiber. Its callers: `closeScope` from `scope` (the close) and from
           `closeHeld` (`within`), and `shutWith` from `shutAll` (the scope's finaliser, run where
           the fiber in the scope's function is cancelled) and from `deferRoots`. The hole of
           #2653: now `scope` has `Contract.runs_on` by name (`runsOnBody`, row 9). `within`'s
           scope has no deferred finalisers (`defer` takes a `Scope`; `scope` and `openRoot` alone
           answer one), and `deferRoots` runs a root's in a new fiber (`cleanupFiber`), whose
           finalisers are `defer`'s handlers (row 9, `Fn.defect`). `closeRoot`'s and the
           teardown's `deferral` `roots` call is that path.
        5. *The run loop*: `loop` applies a fiber's continuations, and `resume`, `join`'s
           `outcomeOf` and `joined`, `firstOf`, `waitAll`, `countDown`'s wake, `wakeDue`,
           `realSleep`'s timer, `runSoon`'s work, `callAs` and `begin` the code of a fiber the walk
           walked after a switch point, or a fiber's start: switch points (item 12, *A switch
           point*) and row 9 (`Fn.forks`, `Fn.starts`). Another fiber that runs in a call cannot
           mask or lend the calling one.
        6. *Host scheduling*: `macrotask` (`immediate`, `portTasks`), `schedule` and `fromHost`
           (`queueMicrotask`), `arm`, `armS` and `realSleep` (`setTimeout`), a scheduler's `run`,
           `more` and `requeue`, `drainFromS`, `Browser.Events`' frames
           (`requestAnimationFrame`): drains outside any fiber, or switch points: no row.
        7. *Hooks the runtime runs*: `drain`'s `turn` (`onTurn`), `guard`'s and `failed`'s
           `defect` (`onDefect`, `chainDefect`), `failedS`'s scheduler hook (`scheduler`,
           `schedulerWith`), `countDown`'s idle and count hooks and a scheduler's `ended`
           (`onSchedulerIdle`, `onSchedulerCount`, `stopScheduler`'s `done`), `allEnded`'s and
           `allEndedS`' `told` (`shutdown`'s `done`), `onShutdown`'s function, `releaseAll`'s
           releases, `complete`'s observers (walked lambdas of `join`), a wait's canceller
           (`callback`'s `register` answers it, lost to JavaScript), `Log.emit`'s sink
           (`setSink`, `withSink`; `sync`, so it parks no fiber): `Fn.defect` (row 9, *A defect*
           (c)), or the default (row 8). The platforms' `Inline.taskScope` (`onTurn`,
           `onDefect`) and `Hosted.hear` (`onShutdown`) install hooks of their own.
        8. *Finaliser lists*: a fiber's `finalizers` (`pushFinalizer`: `bracket`'s release,
           `onExit`'s handler, the slot restores of item 3, `withScheduler`'s `unlend`,
           `openScope`'s `shutAll`), applied by `cleanups` and `withSlotsOf` in an unwinding fiber
           after `stopChildren`, or by the teardown's fiber; a scope's `deferred` (`defer`),
           applied by `runEach` under `runDeferred`'s mask (item 4): `hookBracket`, `hookExit`,
           `hookDefer` (row 9).
        9. *Functions the platforms hand to JavaScript*: `Hosted.job`, `later`, `tap`, `hook`
           (`host (withSend body _)`), `mapJob`, `mapLater`, `mapTap`, `runJob`, `callJob`,
           `afterRender`, `through`, `run`, `hear`; `Listen.callback`, `open`, `close`, `take`;
           `Browser.mountAt`; `Inline`'s `send`, `applyFrom`, `own`, `stop`, `callNoted`, `pass`,
           `loadRows`, `loadShapedRows`; `cloudflare`'s task arrays, resolvers and timers;
           `node`'s `Io.run` (`Task.start`, row 9), `WebSocket`, `ChildProcess` (`bracket`, item
           1), `Rt.rows`: the function is lost (rows 6 and 8: the default), so no writer, no
           reader and no hosting function arrives there. The runtime's `send` (`withSend`'s
           `λmsg → …`) runs `update`; it is no exemption (*Descendants of a masked fiber*,
           amended 2026-11-24), and what `update` does there is item 12.
           *Corrected 2026-11-26 (#2695):* this item said that `update` "is `sync`: it parks no
           fiber". That is true and not enough. A `sync` function can start a fiber
           (`Task.spawn` does not park), and `send` can be called from a fiber the program masks or
           lends, so a hosting fiber that `update` starts can have a masked ancestor (item 12).
        10. *Fibers the platforms start*: `spawnIn` in `Inline.commands` and `startWork`, in
           `node` `Http.Server.loop` and in `browser` `Worker` (its work is no writer or reader,
           *Down*); `spawnDetached` under `withScheduler` in `cloudflare` (`Fn.runs_on`, row 9);
           `spawn` in `Http.Server.open` (`Fn.forks`).
        11. *`within`'s users*: `par`, `par3`, `parOk`, `forEach`, `forEachOk`, `raceAll` (and
           `race` over it), `raceOk` and `timeout` close their scope through `closeHeld`: item 4,
           no deferred finalisers.
           What runs their branches is `begin`, `startIn` and `callAs` (row 9, `forksParams`,
           and the walked contracts).
        12. *Program functions the runtime runs on the calling fiber* (*added 2026-11-26, #2695*).
           The runtime runs some program functions in the same JavaScript call as the program
           code that called into it, at once or queued behind the dispatch in progress and
           applied before it ends. So they run in whatever state the program left its fibers
           in: inside a fiber that the program masks (`Task.uninterruptible`), lends
           (`withScheduler`), or started under a masked one, or while such a fiber is parked. A
           function of that kind that starts a hosting fiber starts it where a masked ancestor can
           keep the fiber running after a throw (*Descendants of a masked fiber*). The sites:
           - `Inline.send` (the runtime's `send`, from `Hosted.withSend`, `Cmd.Now`'s `callJob`,
             `eventEntry`, `run`) applies the program's dispatch: `update`, the render after it,
             which runs `view`, the helpers of `view`'s holes and the row and key functions of
             its `For` and `Show` forms (`formCalls`, `runtimeCall`), and `onUrlRequest` and
             `onUrlChange`. `run` applies the mount: `init`, the first render, `subscriptions`.
             These are the functions of the entry's record. `entryCall` hands each one to
             `flowCode` at the default use (`Use.entry`, §6.13), as every other function value the
             walk loses meets it: a function whose contract has `hosts` is refused there
             (`judgeUp`, *Up*), and so is one that writes the contents of a cell it captured
             (`writesCapturedBut`). A helper of a hole is a call in `view`'s frame, so its
             `hosts` is `view`'s (`hostsCall`), and the default refuses `view`. A row or key
             function of a `For` or a `Show` is a value of the markup's own: it meets the default
             use where the markup is evaluated, and a hosting one is refused there (as before this
             item). Before, the entry's functions got only `flowCaptures` and `defaultParams`,
             and no rule read their `hosts` or their writes of captured cells: an `update` that
             forked a hosting fiber, run by a `send` inside `Task.uninterruptible` in a fiber
             that `Task.start` started, was wholly accepted, and the hosting fiber read the cell
             its child's throw left half-written (code reader CR9's `e_updstart`, TRAP under
             `--sanitize-lists`); and an `update` that wrote in place a list in a cell `main`
             made, which a command had read before it sent the message, changed what the command
             logged after (the lane's reviewer's `capw`, `cells.mjs`' `capUpd`, `capUpdHelper`,
             `capView`). A record handed by name (`Tea.element app`, `app` top-level data) was
             refused before: a function in top-level data meets the default use where the record
             is made (row 6).
           - An event's handler and its `via` reader (`Inline.on`, `send f event read`): a
             value at a markup item that the runtime keeps (`keptItems`), lost to the default
             (row 8). A DOM event can be dispatched inside a call the program makes.
           - A `Log` sink (`Log.emit` runs it in the calling fiber), a hook, a finaliser, a
             `Sub`'s or a `Cmd`'s function, a `map`'s function: each reaches the runtime through
             a call, at a holder whose contract the walk reads (items 7 to 9, rows 8 and 9).
           The pessimistic side: an `init` or a `view` that starts a hosting fiber is refused,
           also where the runtime runs it at the mount, in no fiber; an `init` that hands a
           hosting function to `Task.start` is refused (a start makes the frame hosting,
           *Descendants of a masked fiber*), also where the root fiber has no masked ancestor;
           and an `update` that starts one is refused, also where no `send` is ever made from a
           masked or lent fiber.
        `browser-tea` and the `dom` lowering are out of this list's scope; `browser`'s `Worker`
        is listed where it calls `Task`.
      No function is refused as a value for having `Fn.runs_on` on a parameter (unlike (a)): a
      writer or a hosting function never reaches a holder the walk does not follow (but the start of
      a fiber of its own, *Down* and *Up*, as amended for #2622), so a mask that
      code the walk does not know runs reaches none of them, and the call of that code revokes the
      frame's own writers. It is the pessimistic side: a writer or a reader that calls `Task.bracket`,
      `onExit`, `Semaphore.withPermit`, `Random.step` or `Url.Parser.parse` (whose generators
      and parsers are functions in data, code the walk does not know) is none; a fiber that writes
      the cell inside a mask is refused even where it is the cell's one writer (`cells.mjs`'
      `runon.maskWrite.*.dead`); a frame that registered a writer and then calls such a function or
      its own function parameter is refused, and so is one that calls a hosting function after such a
      call; a hosting function handed to `Cmd.perform`, kept in a list or answered by a wrapper is
      refused, also where the wrapper is only forked after, and a function
      that starts a reader is one; `Task.spawnIn`'s work is no writer or reader, since its scope can be
      a root that the first fiber started in it listed under another scheduler (the lane's
      reviewer); and a frame's write in place inside `withScheduler`'s work while a reader
      is registered is refused even where every reader is a child that the stop cancels
      (`cells.mjs`' `runon.*`; `run/CellRunsOn` and its live twin).
    `run/CellFibersInPlace` and its live twin `run/CellFibersInPlaceLive`.

13. **A callee's paths** (`Contract.paths`, `Frame.publishPaths`, `tagPaths`, `pairLive`). *Withdrawn 2026-12-30 (#3341), whole: only a renewal published a path, so no write of a list or a record was judged on one (R4 measured it: no fixture's verdict reads `Contract.paths` once renewal is gone): no frame follows a cell (item 14, *What goes*).
    The text records the rule as it was built.*
    *Added
    2026-11-22 (blind round BN's undo app).* A run of a body whose answer is a `case` (its outermost
    `case` in tail position, in no arm of another: `path_ctxs`) goes through one arm of it, its
    **path**. The union of item 3 and the flags of §4 name what every path does at once, and a caller
    read the writes of one path and the renewal of another as one run: after `apply r Undo`, whose
    `Add` arm writes `present` and whose `Undo` arm moves the old `present` to `future`, a read of
    `future` read the written `present` (`later-use`). So a walked body that renews a cell (item 3)
    and has two paths or more publishes, for each path:
    - **its writes**: each parameter location that a demand marks (§5) whose context can be on a
      run through the arm (`ctxOnPath`: the arm, an arm inside it, an arm of another `case`, or none),
      followed through the runs as `markAtoms` follows them (`pathMark`); a demand in no arm of the
      `case` is in every path;
    - **its renewal** (item 3), from each return point whose context can be on a run through the
      arm, each join read with only its values whose arm can be on it (`restrictPath`). A path whose
      values are the parameter itself renews nothing, and its caller reads the cells there as it reads
      the union's own cells: a written location's as a new name (`oldNames`, in `renewHandle`; read
      as the cells they were, a write before the call was judged against them, and BN's undo programs
      with loans were refused).

    Every other fact (what the body reads, lets escape, answers, marks, hands its function
    parameters, the claim of item 5, and the union itself) is the one contract. Where no path says
    less than the union, none is published. A location that the union writes and no path does (a
    flag a check set after the walk) is written in every path (`pathWrites`).

    A caller that applies the contract to its arguments (`applyAt`; not a contract of words) reads
    the call as a `case` of its own whose arms are the paths, made once at the call (`path_case`,
    a `case` of no instruction). A location that some paths write and others do not is one demand,
    judged on runs through the paths that write it (`Demand.paths`, `judge_set`: `atomLive` and
    `armLive` read a context as live where one of them can be on a run with it). The call makes one
    version (item 5), as before, with the union's claim; each location holds, from each path, its
    renewal there, or its old contents where the path renews it not, and a cell that one path alone
    puts there holds the path's arm as its context (`tagPaths`): it is in the location on a run
    through that path only. A cell that two paths put there, and that has no path's context yet, is
    kept once for each of them with that path's arm; one that more paths put there, or that has a
    path's context already, keeps the context it had (one context names no set of arms: the
    pessimistic side) and is kept once, since copies for more paths, or at every call, multiply the
    cells of a chain of calls past the budget (§8; BN's undo app, twelve calls of six paths). A cell found through the
    paths of several calls keeps every arm (`meetPath`, a meeting that names them all, up to
    `path_chain_max`, past which the newest is dropped: the pessimistic side), since a run through
    two calls' paths is told from another by any of them; `meet` keeps two, and a chain of five calls
    read the second's arm as dropped. A context has two parts (`splitCtx`): the chain of calls'
    paths and the other arms; an arm of a `case` meets the second part only (`meetArms`, `meet`'s two),
    and the chain the first (`joinParts`), so the arms of the frame's own `case`s are kept as they
    were before calls had paths: in `meet`'s two places, a path's arm pushed out the arm of an `if`
    that told a write in one of its arms from a read through the other. *Amended 2026-12-29
    (#3329):* the two parts are now an atom's fields: `Atom.ctx` is the chain alone and
    `Atom.first` and `last` the arms, so `joinParts` is gone and `splitCtx` reads a context that
    is one part only (§8.1, *Item 3, amended*). An arm around a path of the
    chain (the call is in that arm) adds nothing (`chainInside`), as `meet` keeps the inner of two
    nested arms. The later-read test (§5 test 4) compares a holder's cell with a written
    cell only where the two can be on one run (`pairLive`, `ctxPair`: no two arms of one `case`): a
    cell that a later read finds only through one path and that the write finds only through another
    is not read after the write on any run. That holds of every context an atom has, the arms of the
    frame's own `case`s too (§6 rule 7): before, only the holder's context was tested, against the
    write's. A cell's own name in a version (an entry's own atom) has no context, so it is a holder
    on every run. The paths are the callee's runs, whatever the caller
    holds: no claim of the caller's is read for them. A function that a callee runs within its call,
    a writer's run (item 12), a call in a hole of markup and a contract of words read the union, as
    before. A contract read from another module keeps its paths (`dupContract`). Two contracts of a
    round join path by path, and a contract with none is read as each path being its union; two with
    other numbers of paths join to none. A path that leaves a location what an earlier path leaves
    there copies its cells, not their sources again, and a write judged on some paths of one call
    climbs the contexts once (`judgeCompat`): the paths of a call are arms of one `case`. Each path
    read at each location, each cell placed in a path, and each demand and return point a callee
    places in a path is work (§8). The paths cost work where they accept: a write judged on fewer
    runs is compared with more holders before it is accepted, so BN's undo app with thirteen calls in
    one function (`dup3`, a copy of `apply`'s call), which the base accepts near its budget, now
    passes it (`limit`).
    What it does not cover: a callee's paths are the arms of its own answering `case`, not those of a
    function it hands a cell's row (the `Just` and `Nothing` arms of the callback in `Ref.update r λh
    → case …`), nor those of a callee it calls in an arm; such a callee's renewal is one union in each
    path, so BN's undo app with `Undo` and `Redo` callbacks that keep `h` on `Nothing` is still
    refused (`later-use`). And a `case` in the caller whose arms make versions of one cell joins them,
    and a later call is refused `disjoint` where one arm moved a cell another arm left in place.
    `run/CellCalleePaths` and its live twin `run/CellCalleePathsLive`.

What it does not cover yet, each a refusal: a reader that the frame joins before the contents leave it
(`n = Task.join a; ( Ref.get r, n )`): what it read at the return point escapes, although it no longer
reads (`cells.mjs`' `reader.joined`); a writer of a cell the frame did not make (a parameter's, a
capture's: a closure spawned inside `Task.scope`'s body, `cells.mjs`' `param` and `scoped` shapes); a
writer whose closure goes to `Task.par` or `race`, whose contract's answer names the closures' cells, so
the handle escapes with what the answer can hold; a writer or a reader at any holder that does not start it in a new fiber (a
list, unknown code, a wrapper a callee answers, `Task.spawnIn`: item 12, *A defect*, (d)); a closure that only stores into the cell; a closure that writes the contents of a cell it captured
and goes where the walk does not follow it and is no writer (items 11 and 12; `browser/tea/BallMachine`,
where the closures go to the runtime); a handle handed to the frame's own function
parameter, which shares it (`run/SanitiserCellLoanKeptApart`'s `handed` and `modified`); and a handle at a
part of a root (a record's field, a tuple's part), which is no tracked root whole and is shared at its
first renewal.

14. **The borrow: `Ref.with` replaces `Ref.get`** (*specified 2026-12-29, built 2026-12-30*; the owner's
    decision on #981 of 2026-12-29, which replaces the loan of 2026-10-25; the measurements and the
    choices are research report 172, the slices `plans/ref-with.md`). Its rules land in order: (P)
    in slice R1, (B) and the lowering in R2, (S) and (L) with the removal of `get` in R3. Until R3,
    `get` and items 1 to 13 stand beside them, as built. From R3 on, this item is the rule for `Ref`,
    and the parts of items 1 to 13 that it names under *What goes* are deleted with their code in R4.
    *As built (2026-12-29, #3338):* (P) is built: `Ref.update` and `Ref.modify` write `pure`, and the
    effect checker refuses an impure function there, `impure_callback`, but for calls into `Debug`.
    *As built (2026-12-29, #3339):* (B) is built, with `with` and the lowering; `get` and items 1 to 13
    still stand beside them. `cellborrow` is a word of the walk's column (`Ast.OwnWord3`), refused
    anywhere but on the `pure` second parameter beside a `cellread` first (`own_cellborrow_word`). In a
    contract it is `Fn.borrow` on that parameter, and `cellmodify`'s function carries `Fn.pair_apart`
    (`Contract.Fn`; ownership block version 20). A use of a function whose `Fn` carries either is judged
    at the function handed (`Frame.borrowAnswer`), cause `borrow`. A known function's answer is read at
    the type the call hands it, the cover of its own parameter's layout by the argument's
    (`Frame.handedAt`), so `List.copy` of a `List Int` answers no part, and a source in a part of its
    parameter is refused. A source in a capture is refused where the frame does not know that capture's
    function, or handed it the parameter, unless the capture is the frame's own function parameter,
    which then takes the fact (`FnDraft.borrow`) as the frame's own function parameter handed directly
    does. A function held below a parameter or a value, and one of no code, is refused. For
    `pair_apart`, a source of the first part that meets one of the second (the same site, the same
    location of the same parameter, or an answer and the parameter it came from) is refused. A write
    of what `with` lends is refused as any write of a parameter its callee reads again (`supply`). A
    run of the cell's function while `Ref.taken` is in the cell is no news to a caller, so core's
    `update` and `modify`, which store it before the run, keep their words (`Check.falseSwitch`); and
    `cellborrow` implies `once returned` when core's walk is compared with the words
    (`Check.borrowWords`). On a chain that runs no checker (`platform.Chain.copiesLists`) nothing
    refuses a kept part, and every write there copies.

    **The surface** (`core/Ref.beni`; `transparent-effects-proposal.md` §17.4, amended the same day):

    ```
    pub opaque cell type Ref a
    pub make   : consumed a → cellnew Ref a
    pub with   : cellread Ref a, cellborrow pure (a → b) → b
    pub set    : cellwrite Ref a, consumed cellstored a → ⊤
    pub update : cellwrite Ref a, cellupdate stored pure (a → a) → ⊤
    pub modify : cellwrite Ref a, cellmodify stored pure (a → b × a) → b
    ```

    `get` is gone, with no restricted form for contents that hold nothing writable (report 172 §4
    (a)): `Ref.with counter identity` reads an `Int`. `pure` is the marker of `language.md` §5.4's `sync`
    row (amended 2026-12-29), demanded as `sync` is (`transparent-effects-proposal.md` §15.3), and it
    replaces `sync` on `update` and `modify`. `cellborrow` is a new word of the checker's column, on a
    function parameter after a `cellread` first parameter: the function is handed the contents
    `borrowed`, at once and once (`Fn.once`), and its answer is the call's result. Every operation is
    `impure`, as before.

    **A part.** A *part* of a value is each of its locations (§4.1) of kind list, record, dict, opaque
    or var, at it or below it, and each such location that a closure at it or below it captured, read
    as the closure's (§6 rule 3, as a read of a function value is: item 5, amended 2026-12-07). A scalar
    has no location, so it is no part. A handle (kind `cell`) is no part: what it holds is reached only
    through the five operations above. A closure location of the contents is no part either: what it
    captured is not elsewhere in the contents (rule (L) below), and its body writes no capture in place
    once it is stored, since a store is a holder the walk does not follow (§6 rule 3). But the layout
    below `◆` says nothing of what a stored closure captured, so **what a closure of the contents
    holds or answers is `outside`** (§3.1) to every frame: to the caller that `with` or `modify`
    answers the closure to, and to the function that `update` or `modify` hands the contents `free`.
    No frame writes it in place or stores it (§5 test 1), and a closure of the contents is the only way
    to it. A tuple and a constructor are no part, and their locations below them are.

    *Amended 2026-12-30 (#3360; manager's decision 2026-12-30 following the owner's rule that safe
    code is not refused; the owner may reverse):* **a value of a foreign (host) type is no part**, as a
    handle is no part. (B) protects only what beni writes in place, and no beni code writes a host
    value: a `WebSocket` or a `Request` is written only by the host, through `foreign` rows whose words
    are trusted (§6 rule 10). So `Ref.with r identity` of a `Ref (List Socket)`'s element, or a
    record of a name and a socket built from the contents, keeps no part. Where a foreign type has
    type arguments, the arguments' parts still count: a `Js.Array (List Int)` keeps the lists. The
    checker gives such a value its own place kind (`Place.Kind.host`), read as `opaque` everywhere
    but in (B) (`Frame.isPartAt`) and (S) (`Frame.noPartAtom`, `Frame.holdsPart`);
    `check/good/RefWithHostValue` and `run/WebSocketArena` pin it.

    **The invariant (I).** Outside the run of the function that `with`, `update` or `modify` hands the
    contents, no value of the program holds a part of a cell's contents; and the contents hold no cell
    at two of their parts. Four rules make it. Each is judged in the frame of the call, by §5 and §4.4
    as they stand, and no rule follows a cell from one call to another:

    - **(S) A store is a move.** What `make` and `set` store, what `update`'s function answers and the
      second part of what `modify`'s function answers go into the cell. Each part of the value is a
      demand at the call, judged as a write of its atoms (§5: permission, no other operand, no escape,
      no later read). The exception is a part of the old contents that the function was handed `free`:
      the function owns it, and the cell takes it back. A part that a closure captured is the closure's
      parameter's or capture's, and the holder judges the demand where it runs the closure (§6 rule 3;
      `update`'s function runs within the call, once). So a store is refused where the value is read
      after it (`Ref.set r xs` and then `List.length xs`), where it is top-level (`Ref.make defaults`:
      permission), where a caller still holds it (a parameter: the demand is in the contract, and the
      caller judges it), and where a closure stores a value it captured and can run again
      (`λ⊤ → Ref.set r items` in a handler: the second run stores the cell's own contents, which a
      write in between changed). The fix is a copy of the value made down to its parts, or a read of
      it before the store.
    - **(L) A store holds each cell once.** The stored value is `linear` (§4.4, *Duplicates*): no cell
      at two of its parts, a closure's captures counted at the closure's location. `{ s | a = s.b }`,
      `( xs, xs )` and `{ items = l, k = λ⊤ → l }` are refused at the store. Then the contents that
      `update` and `modify` hand their function hold each cell once, and the function's parameter is
      apart at every place, as a parameter is by the apart-arguments rule (§4.4).
    - **(B) A borrow keeps nothing.** `with`'s function is handed the contents `borrowed`: it writes
      none of them (a write of a part is refused by permission, and the fix is `update`). Its answer
      holds no part of them, at any location (`Ref.with r λxs → xs`, `λxs → List.at xs 0` of a
      `List (List Int)`, `λs → s.items`, `λs → ( s.items, 1 )`, `λs → Just s`, `λxs → λ⊤ → List.length
      xs` are refused). A value it builds new, a scalar, a handle and an explicit copy are no part:
      `λxs → List.length xs`, `λxs → List.map xs f` (of scalars), `λs → { n = s.n }`,
      `λs → List.copy s.items`. The first part of `modify`'s answer holds no part of the second, which
      the cell holds after the call; it may hold a part of the old contents that the second does not,
      which leaves the cell with it, owned: `Ref.modify r λxs → ( xs, [] )` takes the list out with no
      copy. Only a part reached through the contents' layout leaves owned: what the function took from a
      closure of the contents (`Ref.modify r λg → ( g ⊤, … )`) stays `outside` (*A part*, above;
      the review of this item: `l` stored behind `λ⊤ → l`, answered by `with`, then taken through
      the closure and pushed onto, changed what the answered closure reads).
      A function the call does not know (the frame's own function parameter, a value of no claim) is
      judged through the frame's contract: (B) is a fact of the frame's function parameter (`Fn`,
      as §6 rule 8's *A write of what a function parameter answers* is: its answer may hold no part of
      what it is handed), which every caller judges at the function it hands, as `pure` travels. So `peek r f =
      Ref.with r f` is accepted, and `peek r identity` of a `Ref (List Int)` is refused at the
      caller. A function of no contract is refused. (S) and (L) treat the answer of `update`'s and
      `modify`'s function the same way.
    - **(P) The function is pure.** The function that `with`, `update` and `modify` are handed may be
      neither impure nor suspend (`impure_callback`, the effect checker's, as `sync_boundary` is). So it
      calls no `Ref` operation, of this cell or another (each is `impure`), reaches no switch point (it
      runs no other fiber: item 12, *A switch point*), and stores nothing anywhere. What it was handed
      can leave it only through its answer, and (S), (L) and (B) judge that answer. This is the
      no-re-entry rule of the owner's decision. It is proved by the effect bits the checker infers
      already, not by a test of cells: report 172 §3 has the reasons.
      *Amended 2026-12-29 (the owner, approving this item on #3342): **pure, except calls into core
      `Debug`.*** A function whose only impurity is a use of core `Debug`'s values (`log`, `todo`,
      `toString`, `logAs`, `toStringAs`) counts as pure for (P). `Debug` reaches no cell and runs no
      fiber: `log` writes a printed copy of the value to the console and answers the value it was
      handed (`returned`, so (B), (S) and (L) judge that answer as the value), `toString` reads, and
      `todo` throws, which *A defect* below covers as any throw. And `--release` refuses every build
      that reaches `Debug` (`debug_in_release`), so the exception never ships. The effect bit that
      carries it is `transparent-effects-proposal.md` §15.1's `effectful` (amended the same day). The
      one thing a program can see of it is in a browser's developer tools, which may show a logged object
      as it is when the row is opened, not when it was logged: a display of the console, which is no value
      of the program.

    **Every write through a cell is in place.** A write of a cell's contents in place is made only in
    the function that `update` or `modify` hands them `free` (item 2), and §5 judges it in that
    function's frame alone: by (I) nothing outside the function holds them, by (L) its parameter's parts
    are apart, and by (P) no other code runs while it runs. Where the handle goes does not change that:
    into a closure that the page, a command, a fiber or unknown code runs, a list, a record's field, a
    top-level value. A handle is no part, and the contents behind it are reached one run at a time. So
    the cell refusals of item 11 (*any other holder*, `call`: a closure that writes the contents of a
    cell it captured and goes where the walk does not follow it) and of item 12 have nothing left to
    protect: the Ball machine's refusals of its closures (#2589, #3288, the app on draft #3290) are
    accepted by design.

    **What goes** (slice R4). With no holder of a cell's contents outside a function a row hands them, no
    frame follows a cell: item 3 (renewal), item 4's tracking of a cell's contents (`Root.tracked` for a
    handle, `Frame.cellResult`, the handle below a part of 2026-12-28), item 5 (versions, the claim
    `renew_shared`, a read of a closure's captures at the read), item 6's joins of versions and shares,
    item 7, item 8 (`shareCell` and every share), item 9 (`flowRenews`), item 10, item 11's cell half
    (`captureContents`, `captureCells`, the replay of a callee's moments (C), `storeNamed`,
    `duringCells`), item 12 whole (switch points, writers, readers, probes, marks, revocation, the
    defect bit `Fn.defect`), and item 13 where no program but a cell's depends on it (R4 measures it:
    a callee's paths that only a renewal reads go; a path that a write of a list or a record is judged
    on stays). The text that other sections build on that machinery goes with it, each paragraph marked
    withdrawn where it stands: §5.3's park times and the runs of writers and readers, §6 rule 2's
    versions and the functions held below a version, §6 rule 8's and §8's budgets of item 12; R4's
    pull request lists each. Each goes with its fixtures' live twins where the hazard can no longer be written, and
    each twin whose hazard can still be written moves to the rule that now refuses it ((S), (L), (B)).
    What stays: item 1 (the layout below `◆`, read only for the parameter of the function a row hands
    the contents and for the stored value) and item 2, whose rows are now these:
    - `cellnew`, `cellstored` beside `consumed`: the stored value, judged by (S) and (L);
    - `cellread` with `cellborrow`: the function's parameter is the contents `borrowed`, its answer the
      result, judged by (B);
    - `cellupdate`, `cellmodify`: the function's parameter is the contents `free`, its answer (or the
      answer's second part) judged by (S) and (L), and `modify`'s first part by (B);
    - `cellempty`, `cellcomplete`, `cellread` with `lent` and `lentoptional` (`Deferred`,
      `Task.Fiber`): unchanged. Their contents are `outside` from `cellempty` on and escape at
      `cellcomplete` (`Deferred.complete`), so no frame may write a loan of them (§5 test 1) and none
      needs a version.

    **A defect.** A throw in `update`'s or `modify`'s function after it wrote the contents in place and
    before the store leaves in the cell a value that plain code would not have left there (item 12, *A
    defect*), and code that runs after the throw can read the cell (`Task.onDefect`, a scheduler's
    hook, a finaliser, a sink). Once a handle can go anywhere, no rule of the walk sees that code. So
    the lowering takes the contents out of the cell for the run of every `update` and `modify`
    (`backend.md` §4, *`Ref.with` is its function's body*): the cell holds a sentinel while the
    function runs, and `with`, `update` and
    `modify` stop the program with a defect where they find it. A read after a throw is a defect, never
    a stale value. (P) makes the sentinel unreachable on every other way: no `Ref` operation runs while
    the function runs. Were a trusted word wrong and an operation of the cell ran inside the function,
    it would meet the sentinel too: a defect, not a lost or a stale write.

    **Fibers.** No rule of its own. (P) puts no switch point in a function that holds the contents, and
    outside one nothing holds them, so no fiber can see a write before its store. The loan rule (item
    12) goes with the loan. The cell loan rule of #3311 is declined.

    **The messages** are §14's, amended 2026-12-29: `borrow_escapes` for (B), `stored_still_used` for
    (S) and (L), `impure_callback` for (P).

    *As built (2026-12-30, #3340):* (S) and (L) are built, and `get` is gone. A `consumed` parameter
    beside `cellnew` or `cellstored` (`make`, `set`) writes each of its locations (`flag_w`), and a
    row with a `cellstored` parameter is a cell's row (`Contract.cell_row`) as one with `cellnew`
    is; the demands of a cell's row drop each atom that is no part (`DemandIn.parts_only`: a handle,
    a closure, a host value) and ask nothing of a value whose type holds no part (a number). A
    `cellstored` parameter with no `consumed` beside it is core's alone (`own_companion` elsewhere):
    core's private `store`, by which `update` and `modify` keep their function's answer, which
    their caller judges. That caller judges it at the function handed (`Frame.storedAnswer`, at
    `Fn.once` without `Fn.borrow`; the second part where `Fn.pair_apart`): a source in the old
    contents is the cell's; a value the function made is its own where the contract names no other
    holder of it (`freshOwn`); a capture is a write demand at the call, with its atoms renamed in the
    renewal (`answerSrcs`), as a capture written by a function run once within the call is; any other
    source is refused, and the frame's own function parameter takes `Fn.ans_own` for its caller.
    (L) is two tests: a source at two parts of the stored answer that do not hold each other, and, at
    a cell's row, an argument stored whose parts are not apart (`Frame.argsApart`). Each refusal
    whose operation is a `Ref` store is `stored_still_used` (`Refusal.isStore`); a caller of a
    function that stores its parameter is refused through that function's contract, with the code of
    a write (`list_still_used`), since the contract does not say the write is a store (#3366).

    *As built, the corpus pass (2026-12-30, #3340):* the corpus and the examples, migrated, showed
    these programs of no hazard refused, and each is now accepted. (1) `Record.copy`'s answer: one
    fresh object at the field slots of one record is not two parts (`Frame.partApart` under
    `store_apart`), and the slots the copy builds are not the record handed (`Frame.copiedSlots`).
    (2) A store is a move at its own point: the escape of the stored value at that point and the
    other holders of it through a handle or a closure's handle capture are not a second holder
    (`DemandIn.moved`, `Frame.movedOtherReaches`); a capture of the value itself still is. (3) A
    value stored before a park is not marked at the park (item 12's mark): (S) and (L) already
    show that nothing else holds it, and the park's escape still judges it (`Frame.escapeStored`).
    (4) The contents of a cell that a stored value holds are no part of it (`Frame.noPartAtom`,
    `holdsPart`, `holdsList`): `Ref.make r` stores a handle. (5) A cell's row runs its function
    pure and parks no fiber, so a function of core's handed to it (`Ref.with c List.copy`) marks
    nothing (`Frame.applyMarks`). (6) A read of a cell's contents is no host: the `taken` lowering
    makes a read after a throw a defect, so `registerWriter` sets `hosts` for a writer only. (7) The
    questions of one wide answer (a record of 160 fields) are a table of at most 65 536, not 4 096
    (`Frame.Seen`). (8) A handle bound out of a parameter (`case bx of Box r →`) and handed to a
    callee that follows it is read through itself, as the parameter's own handle is: the callee
    probes its contents and publishes the mark (`Frame.partHandleOf`). (9) A worded body whose function
    answers a value that holds nothing a write edits (`bump r f = Ref.update r f` at `Int`) is not
    refused for asking its caller to judge that answer (`Mod.falseFnUse`). At a `List`, no word says
    it, so such a wrapper is a false word: a body that stores the answer and then writes the
    contents in place would otherwise hide that write (`run/WordedCellUpdateWritesAnswer`). A deep copy of a recursive type that holds cells is
    still refused by (B): the collapsed layout puts the contents of its handles at the answer's own
    deep level (#3367). A module that calls `Ref.make` or `Ref.set` makes a write demand, the
    move of its argument: a limit in it is an error now, as in any module that writes a list.
    *As built (2026-12-30, #3341):* R4 is built, and *What goes* went with its code: about 8 000 lines
    of `src/own/` (`Frame.zig` from 32 684 lines to 25 367), and the ownership block is version 21
    (`Contract.renew`, `renew_shared`, the moments, the paths, the switch points and every fiber fact
    of `Fn` are gone from it). Items 3, 5, 7, 8, 9, 10, 12 and 13 are withdrawn whole, and item 4's
    tracking of a handle, item 6's joins of versions and shares and item 11's cell half with them, each
    marked where it stands; §5.3's park times and the runs of writers and readers, §6 rule 2's
    versions, §6 rule 8, and §8's and §9's entries for the cell walk are marked too. Of the corpus
    pass above, (2)'s `DemandIn.moved`, (3)'s mark, (5)'s marks, (6)'s `registerWriter` and (8)'s
    `partHandleOf` went with them: no frame follows a handle, so there is nothing for them to do. What
    is left of a cell in the walk:
    - **No root follows a handle.** A root the frame makes holds `outside` below a handle
      (`Frame.rootLeaves`), so nothing the frame reads through a handle is a value it may write. A
      parameter's or a capture's root holds its own atoms below `◆`, as below any other location.
    - **The rows** (`Check.cellRow`, `Check.wordedFn`). `cellwrite` and `cellread` read the handle
      alone. A `cellnew` answer holds `outside` below its handle. `with`, `update` and `modify` hand
      their function the contents as a new value of the call (`Src.contents`), `free` for `update` and
      `modify`: each part the caller asks of it is a value of its own (`Frame.resolve`), so the parts
      of a pair that `Ref.modify` takes out are apart, as they are in the cell by (L). A worded body
      that reads the contents through a `cellwrite` or `cellread` parameter states no false word by it
      (`Check.falseWord`): `core/Ref.beni`'s `update` and `modify` read with `current`, which has no
      words, where they read with `contents : cellread Ref a → lent a` before.
    - **A closure** that writes in place the contents of a cell it captured is refused wherever it goes
      (`Frame.writesCaptured`, cause `call`). None can be written: (B) lends `with`'s function nothing
      it may write, and `update`'s and `modify`'s function is a frame of its own.
    - **A closure a cell's row stores** (`Ref.make`, `Ref.set`, at any depth of the value: a tuple, a
      `Dict`) lets what it captured escape at the store (`Frame.escapeStoredFns`): the cell is a holder
      the walk does not follow, and before, `captureCells` followed the closure into it. A later write
      of a capture is refused (`run/CellStoredClosureCapturesLive`; the review of this slice found the
      hole). A later read is not: *A part* reads a capture as a part, a move by (S), but no frame
      writes a closure of the contents, so a read after the store sees what the closure sees. A
      closure that `update` or `modify` stores is judged by `storedAnswer`, as before.
    What this accepts, each run under `--sanitize-lists` with the output of the copying build
    (`bench/ownership-sweeps/run.mjs --mode=both`): the live twins of `run/CellDefectHook`,
    `CellDefectReach`, `CellRunsOn`, `CellRunsOnHeld`, `CellRunsOnWays`, `CellRunsWithinKept`,
    `CellScopeClose`, `CellStartedPair`, `CellTopValueCall`, `browser/inline/CellEntryHosts` and
    `CellSendTyped`, each deleted, since no hazard is left in it; `run/SanitiserCellLoanKeptApart`,
    a `.sanitize-lists` fixture now; `run/WordedRowParksAnswer`, which was `build/bad/`; and the Ball
    machine of #3290, ported to `with`, with none of the fourteen refusals its port pinned (the
    closures of #2589 and #3288, the frame callback of #3316, the fresh ball of #3315, `knob`'s limit
    of #3293); the two record copies it keeps are refused without them, as they must be. `check/bad/inline/HostingFunctionInField` was deleted
    with item 12's *A defect*: a throw in a writer leaves the cell `taken`, and a read of it is a
    defect. Every other live twin is still refused, most of them by (S) or (B) at the store or the
    borrow in place of a cell rule at the write.
    *Amended 2026-12-31 (#3366, #3369, #3370, #3371): three precisions of (S), (B) and the message.*
    (1) **A store through a callee is a store to its caller** (#3366, the message alone). A location
    every write of which is a store into a cell, made by a cell's row or by a callee whose location
    says so, carries `flag_t` in the contract (`Contract.flag_t`; ownership block version 22), and
    the caller's refusal of that write is `stored_still_used` with a store's words (`Line.store`), not
    `list_still_used`. A location that a body also writes in place has no `flag_t`, and a join keeps
    it only where both sides have it. No verdict changes. (2) **A function run once that answers a
    capture moves it** (#3369). Where the frame's own function parameter is handed to a cell's row
    that stores its answer (`Ref.update c g`, `Ref.set c (g ⊤)`), the caller asks the function it
    hands to answer its own (`Fn.ans_own`), as before. A capture in that answer is now judged as
    `storedAnswer` judges a known function's: a write demand at the call, of the capture's parts,
    where the holder runs the function once within the call (`Fn.once`, or `Fn.runs_once`, the walk's:
    one call of it, or a hand to one holder that runs it once, and kept nowhere; `Frame.captureMoved`).
    A read of the capture after the call, a second run of the function (`g` called twice, or the
    closure called again by the frame) and one function answering into two cells are refused, as
    for a known function. (3) **`Record.copy` handed to a cell's row** (#3370). `Record.copy`'s one
    row cannot say which of its result's locations are the new object's slots: what it makes is now
    named, at each part asked of it, as a cell of its own (`Frame.freshPart`), as the parts of a
    cell's contents are, so the two field slots of the copy are two cells (§11). And a field slot of
    the contents' root record that `with` hands it is no source of its answer (`contentsOwnSlot`, as
    `copiedSlots` drops the slots of an argument): a slot asked directly, and the record's row where
    no field of the record at the call's type holds a part (a record of scalars). So
    `pushOnto undo (Ref.with doc Record.copy)` is accepted, where a hand-written copy was before. A
    field that holds a list keeps it: the copy is shallow, and (B) still refuses it.
    *What stays refused, by decision* (the owner's accepted cost of the API, #3342, and the soundness
    of words): a function that stores its parameter and goes into a value the walk does not follow
    (`r = { f = put }`, a lambda at a type variable handed to `List.map2`: a store made through a
    function); a function its holder runs twice (`fill`'s `f`, which `run/RenewPathsAnswer` copies:
    without the copy two cells hold one list); a function that answers the answer of a function it is
    handed at one place where that answer holds the same list at another (`KnownFnAnswerOtherEntry`'s
    `runSt`: a store made through a function); a worded wrapper of `Ref.update` at a `List` that also
    writes the contents in place on some run, sequenced or not (`Mod.falseFnUse`: the comparison
    that keeps a platform's words true). Still open, precision: `List.concat`'s answer holds its
    elements `twice` (its walk cannot tell its iterations apart), and `Ref.modify`'s pair test joins
    the arms of a `case` (#3371); a deep copy of a recursive type that holds cells (#3367: the
    collapsed layout puts a handle's contents at the type's own deep level).

## 14. What a refusal says

*Added 2026-12-28 (#3220).* A refused line that stops the build (§7) is an error diagnostic whose
message is built by `src/own/Refusal.zig` from the refused lines, in the shape of `ownership-checker.md`
§28.6 (a sentence, the places, the consequence, the fix). Before, the message was the report line
(`call Main.addCard model.board.cards[*].tags= is refused: later-use: …`), with no excerpt, one diagnostic
for each path the walk judged, and the notation of `dump --stage=ownership`. What a refusal says changes no
verdict: the lines that the report prints are the same.

The changes from §28.6:

- **One message for each cause.** The refused lines of one write — the same token, the same operation, the
  same cause and detail, the same later read, the same `Line.record` — are one diagnostic, whatever paths of
  the value they are. Its code is the code each of the lines had: `record_still_used` for a record's
  demand, else `list_still_used`. No refusal is added or dropped, and no code changes: the lines
  `dump --stage=ownership` prints are the same, and so are the positions and codes of the diagnostics.
- **The kind of value.** `list_still_used` is the code of a list's, a `Dict`'s and a `Set`'s write, and of a
  field slot that a call which also writes lists writes (`Line.record` is false there, so the line stops on
  every chain). A code has one title (`frontend.md` §1.1), so its title names no kind:
  `VALUE CHANGED WHILE STILL IN USE` (it was `LIST CHANGED …`, which a record's write also showed);
  `record_still_used` keeps `RECORD CHANGED WHILE STILL IN USE`. The message names the kind by the place
  written: a field slot is a record's, and its fix is `Record.copy`; else the writer's (`Dict.copy` for a
  `Dict.` writer, `Set.copy`, `List.copy`). A function value whose kind of write the line does not say names
  each copy.
- **The parts in words.** What a write changes is said from the base as the source writes it and the steps
  below it: fields of a name stay code (`model.board.cards`), the items of a list or a dictionary are "each
  item of …", the value in a cell "the value in the cell …", a constructor's argument "the value inside
  `C` in …", what a function captured "what … captured". A message of several parts lists them. No label,
  slot or path notation of the report (`[*]`, `◆`, `=`, `⟨…⟩`, `<call …>`) is printed.
- **The places** are the write and, for a later read, the read; a read written before the write that runs
  after it (an argument of the call that reads) says so.
- **The fix** is code where the base is a name or a field of one and every part is reached by fields: the
  line with the base replaced by its copy made down to the parts — `List.copy xs`, `Record.copy r`,
  `{ Record.copy b | cards = List.copy b.cards }`. Elsewhere it is prose that names each level to copy,
  since a copy is shallow: a copy of `b` alone shares `b.cards` and the records in it.
- **An entry's lines** (`update` and the model, or a message) are one message at the program's entry for
  each entry function: the parts of the model, that the runtime hands `update` the model that `init` or the
  last `update` returned, and that each part must be held by nothing else there.
- **The verdict line** is replaced by one sentence of the rule: a value of the kind written is changed in
  place only where nothing else can still see it. The checker's lines do not say whether a refusal is exact.

*Amended 2026-12-29 (#981; specified, not built: §13 item 14, slice R3).* **Three codes for the
borrow.** §13 item 14's rules refuse at a call of `Ref`, not at a write, so each has its own code, with
the shape above (a sentence, the places, the consequence, the fix as code where the base is a name or a
field of one, else in prose). All three are errors, on every platform: no `Ref` operation exists
without them.

- **`borrow_escapes`**, `VALUE KEPT FROM A CELL` (rule (B)). The span is the function handed to `with`
  or `modify`; the places are the part of the answer that holds the contents and, where it is named, the
  name that keeps it. The consequence: the cell's next `update` changes the value in place, and the kept
  value would change with it. The fix answers a copy, made down to the parts kept, or a value built from
  them, and names the take where the cell can give the value up:

  ```
  -- VALUE KEPT FROM A CELL ------------------------------------------ Main.beni:12:22

  The function handed to `Ref.with` answers the list in the cell `log` itself:

  12|    saved = Ref.with log λxs → xs
                                  ^^
  The cell changes that list in place at its next `Ref.update`, and `saved` would
  change with it. Answer a copy:

  12|    saved = Ref.with log List.copy

  or, to take the list out of the cell and leave it empty:

  12|    saved = Ref.modify log λxs → ( xs, [] )
  ```

  The take is offered only where the contents' type has an empty value the fix can write (`[]`,
  `Dict.empty ⊤`); a copy down to a record's list is prose, as for a write's fix.
- **`stored_still_used`**, `VALUE STORED WHILE STILL IN USE` (rules (S) and (L)). The span is the stored
  argument, or the function's answer; the places are the store and the later read, the holder (a
  parameter's caller, a top-level value, a capture of a closure that can run again) or the second place
  of one cell. The consequence: the cell owns what it stores and changes it in place, so the other holder
  would see the change. The fix stores a copy, or reads before the store:

  ```
  -- VALUE STORED WHILE STILL IN USE --------------------------------- Main.beni:20:16

  `Ref.set` gives the list `xs` to the cell `r`, but `xs` is read after:

  20|    Ref.set r xs
                   ^^
  21|    total = List.sum xs
                          ^^
  The cell changes what it holds in place, so `xs` would change with it. Store a
  copy:

  20|    Ref.set r (List.copy xs)

  or read `xs` before the store.
  ```

  For (L) the sentence names both places of the one value (`s.b` is stored at `a` and at `b`), and the
  fix copies one of them.
- **`impure_callback`**, `CELL FUNCTION NOT PURE` (rule (P)). The effect checker's, as `sync_boundary` is
  (`transparent-effects-proposal.md` §15.4): at the function handed to `with`, `update` or `modify` (for a
  partial application or a name, at the argument), naming the calls that make it impure or suspend,
  within the module. A call into core `Debug` is never named and never refuses (rule (P), amended the
  same day). The consequence: the function runs while the cell's contents are out of it, and an
  impure call there could reach the same cell. The fix is prose and an example: do the impure work before
  or after the call, with what the call answers:

  ```
  -- CELL FUNCTION NOT PURE ------------------------------------------- Main.beni:8:24

  The function handed to `Ref.update` calls `Ref.update`, which is impure:

  8|    Ref.update cell λn →
  9|        Ref.update log λseen → List.push seen n
            ^^^^^^^^^^
  A function a cell hands its contents to must be pure: nothing may reach the
  cell while its value is out of it. Do the other work after:

  8|    n = Ref.modify cell λn → ( n, n + 1 )
  9|    Ref.update log λseen → List.push seen n
  ```

*As built (2026-12-29, #3339):* `borrow_escapes` is built, by `Refusal.borrowMessage` from the places
`Check.borrowPlaces` reads off the call: the span is the function handed, the excerpt underlines a
lambda's body (else the function), and the sentence names the cell where it is a name and the contents
by their type's head (a list, a dictionary, a set, a record, else a value). The fix is code where the
answer is the lambda's parameter whole (the copy, then the take where the contents have an empty
value); elsewhere it is prose that names the copies and the take. Two differences from the example
above: the name that keeps the answer (`saved`) is not named (*the answer would change with it*), and a
blank line follows the excerpt, as in every other message of this section, so that the consequence is
wrapped. The `modify` pair, a captured function and a function the checker cannot see have sentences
of their own.

No `list_still_used` or `record_still_used` line names a cell's contents (`◆`) any more: a write of
them is made only in a function a cell hands them, where it is judged as any write of a parameter's
is. `dump --stage=ownership` prints the three as lines of the call (`call Ref.with`, `call Ref.set`),
with the causes `borrow`, `stored` and `twice`; the effect checker's `impure_callback` is no ownership
line.
