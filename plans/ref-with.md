# `Ref.with`: the build plan

The owner's decision on #981 (2026-12-29): `Ref.get` is replaced by a borrow,
`Ref.with : Ref a, (a → b) → b`, whose answer may hold no part of the cell's contents. The functions of
`with`, `update` and `modify` may not touch the cell. `make`, `set`, `update` and `modify` stay. The
cell loan rule of #3311 is declined.

The contract is [`ownership-kernel.md`](../docs/design/ownership-kernel.md) §13 item 14 and §14 (amended
2026-12-29). The surface is in [`transparent-effects-proposal.md`](../docs/design/transparent-effects-proposal.md)
§17.4, the words and the codes in [`language.md`](../docs/design/language.md) §5.4 and §10, and the
lowering in [`backend.md`](../docs/design/backend.md) §4, *`Ref.with` is its function's body*. The
measurements and the reasons for each choice are [research report 172](../docs/design/research/172-ref-with-borrow.md).

The slices land in order. Each leaves `zig build gates` green, and each changes the verdicts of the
fixtures it names in the same pull request. Every slice that changes what a user writes or sees updates
`skills/beni/` in the same pull request.

## R1 — `pure` on a function parameter (#3338)

The effect checker's half. `pure` directly before `(` in a top-level signature of core or a platform is a
demand on the marked class, as `sync` is (`transparent-effects-proposal.md` §15.2–§15.3): the function
may neither suspend nor be `impure`, except through calls into core `Debug` (the owner, 2026-12-29,
on #3342): the checker infers a second bit, `effectful`, impure by anything but `Debug`, and the
demand reads it (`transparent-effects-proposal.md` §15.1, amended). The demand travels through a wrapper's function parameter to its
callers. A refusal is `impure_callback` at the argument, naming the calls that make it impure, as
`sync_boundary` names the ones that suspend. `Ref.update` and `Ref.modify` write `pure` in the place of
`sync`; `cellupdate` and `cellmodify` need `pure` (or `sync`, which the slice keeps accepted for no other
row).

**Done when:** `core/Ref.beni` writes `pure`; `check/good/RefUpdateImpure` becomes
`check/bad/RefUpdateImpure` (`impure_callback` at the nested `Ref.update`), with a wrapper case whose
demand travels; every fixture of report 172 §3's list whose function is impure is changed to do the work
before or after the call, or moved to a `check/bad/` twin where the impure function is what it tests;
`tests/pending/check/bad/inline/RefReentrant` is resolved (refused `impure_callback`) and moved out of
`tests/pending/`; `check/good/RefUpdateDebug` accepts a `Debug.log` and a `Debug.toString` inside `update`,
`modify` and (from R2) `with`, directly and through a wrapper in another module whose only impurity is
`Debug` (the `effectful` bit in its record), and `run/RefUpdateDebugOrder` shows the log printed inside the
update, in place, with `--release --allow-debug` printing the same; `skills/beni/references/effects.md`
says that the function is pure except for `Debug`; gates green.

*As built (2026-12-29, #3338).* As above, with these facts the slice found:

- The function marked `pure` is listed in the lowered module (`Bir.pure_marks`, frontend artifact
  format 33), and a class word in the interface record has bit 12 for `effectful` and bit 13 for a
  `pure` demand (interface format 25). The checker carries the two bits as one level: `pure`,
  `debug`, `impure`, `suspends`.
- `check/bad/RefUpdateSuspends`, `RefUpdateWrapperSuspends` and `TopLevelFixedClassSync` now report
  `impure_callback` where they reported `sync_boundary`, as §15.4's table says. The message says
  "may suspend" when the function suspends and "may be impure" when it is only impure.
- The program scan found seven accepted programs that are refused, not five. The two more are
  `run/CellSinkReads` (a `Log.info` inside `update` and `modify`) and `browser/tea/BallMachine`
  (`Physics.clock` inside `Ref.modify`). The manager took them as the same cost. A third, `run/LogSpanLabel`,
  was a false alarm: `Log.logfmt` only formats, but core classed it impure. #3346 fixed that before R1.
- Edited to do the impure work before the call: `run/CellClosureReadsRenewed` and its live twin,
  `run/CellRunReadsWrittenFresh` and its live twin, `browser/inline/CellRunWithinWritesAfter` and its
  live twin, `run/SanitiserCellLoan`, `run/CellTwoCellsOneListLive`, `run/RefTakeUnseenHolder`'s
  `labelStored`, `browser/tea/BallMachine` and `run/CellSinkReads`. Removed, because purity makes
  them impossible to write: the cell written from inside its own update in `run/RefModify`,
  `run/CellClosureWritesLive`'s `inUpdate`, `run/CellFibersInPlaceLive`'s `switching`, and the
  re-entry forms of `run/RefTakeKeepsLoan` and `run/RefTakeUnseenHolder`. `check/bad/RefUpdateImpure`,
  `check/bad/inline/RefReentrant` and `check/bad/CellSinkReadsLive` keep the refusals.

## R2 — `Ref.with`, the borrow rule and the lowering (#3339)

`core/Ref.beni` gains `with : cellread Ref a, cellborrow pure (a → b) → b`. The checker reads the word
`cellborrow` (kernel §13 item 14, rule (B)): the function is handed the contents `borrowed`, once and at
once, and a part of them in its answer is `borrow_escapes`; the first part of `modify`'s answer is judged
against the second the same way. `get` still exists in this slice, so the loan machinery of items 1 to 13
still runs beside the new rule. The lowering makes the three operations intrinsics with the `$taken`
sentinel in every `update` and `modify` (`backend.md` §4, *`Ref.with` is its function's body*).

**Done when:** `run/RefWith` (each of the forms of rule (B) that is accepted, run, in dev and release);
`check/bad/inline/RefWithKeepsContents` (each form rule (B) refuses: the contents, an element of a list
of lists, a field, a part in a tuple, a `Just`, a closure that captured the contents, a generic `Ref a`;
the `modify` pair that answers its own second part); `run/RefModifyTakes` (`Ref.modify r λxs → ( xs, [] )`
answers the list owned: a push onto it is accepted and runs in place); `emit/core/RefWith` and its release
twin (a lambda, a name and a partial application, in value, tail and discarded position: no closure for a
lambda); `run/RefUpdateThrows` (a throw inside an update that wrote in place, then a finaliser that reads
the cell: the defect, not the half-written value); the message of each code matches §14's examples; gates
green.

*As built (2026-12-29, #3339):* as specified, with the as-built notes of kernel §13 item 14 and §14
and of `backend.md` §4, *`Ref.with` is its function's body*. Two things the slice needed that the plan
did not name: `Check.falseSwitch` treats a run of a cell's `pure` function as no news to a caller (core's
`update` and `modify` store `Ref.taken` before the run, which the walk saw as a value the caller did not
hold), and a borrow's known function is judged at the type the call hands it (`Frame.handedAt`), else
`List.copy` of a `List Int`, whose own contract answers its type variable, would be refused.
`check/good/RefUpdateDebug` gained `with` with `Debug.log` and through `Trace`.

## R3 — every `Ref.get` goes, and the store rule (#3340)

The migration and rules (S) and (L). A one-off script, kept in the slice's branch and deleted before the
merge, rewrites each `Ref.get` the way report 172 §4 (b) classifies it; what it cannot rewrite is edited by
hand, and the commit lists those sites. `get` is deleted from `core/Ref.beni`. The checker reads
`consumed` beside `cellnew` and `cellstored`, and the answers of `cellupdate` and `cellmodify`, as moves
(rule (S)) of a `linear` value (rule (L)), with the code `stored_still_used`.

**Done when:** no `Ref.get` is left in the tree (the corpus, `bench/`, `examples/`, the playground's
samples, `skills/`, `core/`'s doc comments; the design documents keep their history); each fixture whose verdict changes is listed in the pull
request with its reason, by report 172 §4 (c)'s classes; each live twin whose hazard can still be written
is refused by (B), (S) or (L) and says which; `examples/todo/server` passes with the copies that (S) and
(B) ask for (report 172 §5); `check/bad/inline/RefStoreShared` (each form (S) and (L) refuse: a read after
the store, a top-level value, a parameter whose caller reads it, a closure that stores a capture and runs
again, `{ s | a = s.b }`, `( xs, xs )`, a closure beside the list it captured); `skills/beni/references/effects.md`
and `syntax.md` describe `with`, the take and the store rule, and every `beni` block in them checks; gates
green.

## R4 — no frame follows a cell (#3341)

The deletion. With R3 in, rules (S), (L), (B) and (P) hold every cell's contents to the invariant of item
14, so the code of what item 14 lists under *What goes* is dead: item 3's renewal, item 4's tracking of
a handle, items 5 to 10, item 11's cell half and item 12 whole, and item 13 where only a renewal reads its
paths. The kernel's items stay where they are, each marked *withdrawn 2026-12-29* with a pointer to item
14 (rule 2: no section is renumbered).

**Done when:** the code goes; `dump --stage=ownership` prints no `◆` line of a `Ref` and no switch-point,
writer, reader or probe line; every fixture that a cell rule refused and that keeps no part is accepted
and runs in place — `browser/tea/BallMachine`'s eleven cell refusals among them (#2589, #3288) and
`check/bad/inline/RefUpdateShared` and `RefConstructShared`, which move to `run/` — and the live twins
that test a loan, a switch point, a writer or a reader are deleted where R3 left them with no hazard to
write; `bench/ownership-sweeps/run.mjs --mode=both` over `corpus.mjs` and `cells.mjs` (rewritten for
`with` in this slice) shows no program accepted that traps under `--sanitize-lists` or differs from its
copying build; the ownership checker's time on the corpus and `bench/corpus` is measured before and after;
#3290's app builds without its copies; gates green.

*As built (2026-12-30, #3341):* as specified, with the as-built note of kernel §13 item 14. The items
are marked *withdrawn 2026-12-30*, the day the code went. `check/bad/inline/RefUpdateShared` and
`RefConstructShared` stay in `check/bad/`: their `borrow_escapes` refusals are (B)'s and stand, and
only their cell rules' `stored_still_used` refusals went; `run/RefModify` runs the copying form.
`build/bad/WordedRowParksAnswer` moved to `run/`, and `check/bad/inline/HostingFunctionInField` was
deleted with item 12's *A defect*. #3290's Ball machine was ported off `Ref.get` to `Ref.with` in the
slice's scratch; with it, `beni check --platform=browser-inline` accepts the app with none of the
fourteen refusals the port pinned; the two record copies it keeps (`ownBall`, `Record.copy b`) are still
refused when taken out.

## What this plan does not do

- `Ref.Locked` (research 48, the `SynchronizedRef` row), an update whose function may suspend, is not
  built; under item 14 it would take the contents out with `modify` and store them back, and it needs its
  own design.
- A cell-level test of re-entry, which would let a function touch another cell, is not built: report 172
  §3 has why purity is the rule, and what such a test would need.
