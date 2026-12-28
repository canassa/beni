## 2026-12-12 23:30 CET — inline says which lets it keeps

**What I did.** Fixed #2975, two wrong acceptances code reader CR39 found on 6acdd89d9d. `browser-inline`
told v3 it keeps no `let` (`keepsNoLet`), but since 2026-11-23 (7132915dc3, "compile a view's lets and
statements") it keeps a memo node in a slot of the mount from one pass to the next, and since the merge of
master's A11 (1ab12063a0) the compiler keeps a branch `view`'s `Debug` `let` in a slot that every entry of
a pass reads. An in-place update of either was accepted and ran again on the kept value: 13, 16, … where
the copying build shows 12, 13, …. Confirmed on the parents: 5eca4e93a6 refused the memo programs as a
compiler limit, 7132915dc3 trapped on the list form; a0c7b1da81 refused the slot programs.

The fix, kernel text first (§5.3, §6 rule 12, §6.14 and its audit table; `boundary.md` §9.4.6 1.50 and
§9.4.8; `browser-inline.md` §8.2): interface 1.50 hands a lowering `Tree.letReaders` (the root's values
that read each moved `let`), `Tree.mayBeProgramView` and `Tree.valueShape`; `inline`'s `keeps_let` is
`keepsSharedLet`, true for any `let` of a root that may be a program's `view` with more than one reader
or one that is not a plain reader, and `memos` asserts it in safe builds. The check asks it of a tree built
as the emitter builds it (`named_markup_lets`, `markup_value_lets`). The slot's `let` is in no root, so
`MarkupTree.viewLetSlots` names a superset of `Lower.directViewLetSlots` (asserted at each slot), and
`Enforce.keptByLowering` adds it for a lowering that targets 1.49 or later.

**What I learned.** The first superset (any `let` of any root with two readers) refused Sternhalma's
board at the entry: a helper's `let`s are never memo nodes, so the root must be a program's `view`. The
first plain-reader rule refused two safe corpus pages (a markup value let shown by a list hole, a let
handed to another module's function), and they failed to build: on a v3 chain a refusal is a build
error, so precision on markup lets is not optional. The adversarial reviewer found the real gap in my
reader count: `Lower.valueReadsLet` counts a row's capture (and every value with no instruction) as a
reader of every `let`, so a `For` beside one text hole made a memo node my count missed; the safe build's
assertion caught it, and `letReaders` now mirrors that rule; readers are then grouped by the one plain
write they belong to (a hole call's callee and arguments are one write). Verdicts: the v3 dumps of all
3 363 ownership roots are unchanged, only the 14 new pages are new; the ledger is identical
(1 603 demands, 1 571 accepted, 32 refused).
