## 2026-12-27 06:50 CET — A memo node that keeps_let did not report

**What I did**

- #3256, the one soundness fault of round set T: a view `let` read by one text hole, beside an
  eager arm whose `For` rows read the model. `memos` asked the compiler which binding functions
  read the `let` (`valueReadsLet`), which says yes for a row's capture, so the arm's rows counted
  as a second reader and the `let` became a memo node. `keepsSharedLet` read the tree's exact
  readers and told the checker the `let` was not kept. The checker accepted the update in place,
  each pass wrote the kept record again, the fast builds showed wrong numbers and the safe build
  stopped at `memos`' check. Now one function, `letUse`, answers both: `memos` marks only a `let`
  it calls `shared`, and a `one_site` `let` is read by exactly the values the tree names.
- #3257 (dev output): a `For`'s rows were made before a later value of their markup threw, when
  the markup was a helper shown twice (`rowsAfter` stopped too early) or a helper's call inside an
  eager arm (the contexts of one function were entered in first-write order). `contextOrder` and
  `Preparation.defersRows` apply #3245's rule there.
- Pages for the variants (record, list, scalar, `case` arm, nested arms, keyed `For`, a helper's
  `For`, rows that read the `let`), and a generator, `gen-memo.mjs`, that put view lets written
  in place beside arms, Fors, Shows and helpers: two of its first 40 programs crashed the safe
  build at the base, none after, and its 28 refusals are the base's.

**What I learned**

- Two answers to one question will drift. The assert at the memo node was there, and it fired;
  the fix was not a stronger assert but deriving the memo from the same function as the fact.
- The checker hears three relaxing facts from `inline` (`keeps_let`, a handler read at the event,
  a hole evaluated once); everything else defaults to kept, so the audit is short. A helper's
  event-kept `let` is reported as not kept, and is safe because its root has `let`s, so its
  handler is never read at the event and the checker keeps the whole closure.
- The reviews found three more holes, each now a page: the tree's readers name a call's
  arguments and not the call (`ViewLetOtherModuleText`); moving rows past a hole a call computes
  broke `ForRowsBeforeLaterHelperValue`; and rows made at the end of an arm passed a later
  helper's rows (`ForRowsAfterLaterThrowArmTwoHelpers`). Rows after rows that move now move too.
- A page cannot pin what #3244 leaves: with an in-place helper's values evaluated early, a page
  whose rows sit between two calls that log differs from the reference whatever the rows do.
- A memo-less recursion over earlier rows made a guarded function with n helpers cost 2^n: a
  reviewer measured twenty helpers running out of memory. Each answer is now asked once
  (`ForRowsManyHelpersInArm`, 330 ms in a Debug build).
