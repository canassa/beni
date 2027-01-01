## 2027-01-01 11:50 CET — A draft's cells are named by their entries

**What I did.** Lane recs475, issue #3083. Kernel §4.2 named every cell of a call of a draft (a
group member in its rounds) by the call alone. The recursive `repeatStep n model = … repeatStep
(n - 1) (step model)` therefore answered its new board and the new rows of that board under one
name at `.board` and at `.board[*]`, and the entry refused `update`'s in-place toggle. Now a draft's
cell whose site stands at exactly one of the draft's result entries is named by the call and that entry
(`Frame.draftName`; §4.2, amended 2027-01-01). The first-time-user study's `recDraft` pair is now
`browser/inline/RecursiveStepBoard`, which is accepted and written in place, and
`RecursiveStepBoardLive`, whose rows are one list and which is still refused at `.board[*]`.

**What I learned.** The naming can only merge cells, never split one, because it is a function of
the site. So the old "call alone" collapse was for termination, not for soundness. A name for each
site's set of entries was my first version. It made `run/RecursiveTypeOfCellsCopied` pass its work
budget, because a recursive type has many entries. One entry is enough for the board. A site that stands at no
result entry (one that the draft only hands a function, a decoded one) keeps the call's name alone.
