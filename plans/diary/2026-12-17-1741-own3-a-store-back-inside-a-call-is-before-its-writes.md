## 2026-12-17 17:41 CET — own3: a store-back inside a call is before its writes

**What I did.** Fixed #3015, a wrong acceptance from blind round IH: a callee that pushes in place
onto a loan of its cell's contents, called while the caller has a writer fiber of the cell that
writes in place and stores back (`Ref.update ce λl → List.push l 3`), was wholly accepted, also with
the writer joined before the call or cancelled. The 20 programs of the finding were refused at
f08539ac7a and accepted from c140365426 (the ordered-summary redesign of #3005) to 7a161b9eb3.

The cause is one of time, not of names. A writer's run at a played park stores the written array
back under a new name, a version whose run keeps the old name `dead` at the store's time. A write of
the old name at or before that time is taken in by the new name (`isOld`). Item 11 (F) 4 made a play
take no time of its own, so the store's time was the call's time, and so was the call's own write of
the contents the callee read at its park (`W π1`, an `after` source). Now a call that played a
moment judges its writes' old names one step past its time (`Demand.old_at`), and names its renewal
and its answer at that step (`holdTime`), which the clock reserves. Everything else keeps the call's
time. Kernel §13 item 11, amended 2026-12-17 (#3015).

A writer that can no longer run is still played: the frame does not follow a fiber's end. That is
the pessimistic side; the rename at the call's time was the only permissive step.

Fixtures: `run/CellWriterRenamesCalleeLoan` and its live twin (a callee, a wrapper, a partial, a
closure applied at once, a local closure; push, modify, set an element; joined, cancelled; a list,
a `Dict`, a record, a `Set`). A `browser-inline` page has no form of this: a writer fiber in a
command's work is refused by the mask rule of item 12.

**What I learned.** Three forms were wrong before the last one. Moving the call's writes, reads and
marks all to the later time refused a `Maybe.andThen` callback that writes its argument (found by a
dump comparison of `folds-callbacks`, not by the gates) and published a wrapper's callee write as
an `after` of its `run k`. Naming only the renewal later refused a callee that writes and answers
the written list (`run/StoredParamCellAnswered`): the answer names the written value anew too. The
code review of that form found two more safe programs refused (a `List.map` closure beside a writer;
a callee that forks the caller's writer and then updates): the others test and a known function's
capture writes keep the call's time, and a writer the call made runs at its renewal's time. A
`dead` time is a statement about program order; every record a call makes has to say which side of
the plays it is on. The class sweep (1 202 programs) went from 345 TRAP to 0. #3016 is a
pre-existing pessimism the sweep showed (a closure operand over a handle, `disjoint`).
