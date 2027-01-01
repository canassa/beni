## 2026-12-31 21:35 CET — three precisions of Ref's store and borrow rules

**What I did.** Took the five follow-ups the review of `Ref.with`'s store rules left (#3366, #3367,
#3369, #3370, #3371) and fixed three in the checker:

- A callee that stores what it is handed now marks that location `flag_t` in its contract, and a
  caller's refusal of it reads as a store (`stored_still_used`), not a write (#3366). Message only.
- A function its holder runs once within the call (`Fn.runs_once`, the walk's fact) may answer a
  captured list into a cell: the capture is a write demand at the call, as `storedAnswer` already
  made it for a known function handed to `Ref.update` (#3369).
- `Record.copy` handed to `Ref.with` answered a record whose two field slots were one cell, so a
  store of it met itself (`disjoint`). Its new object is now named per part asked, and a slot of the
  contents' root record is no source of its answer (#3370).

Probing the rest on master showed four of #3371's programs accepted already since no frame follows a
cell (nested `List.update`, a cell inside a cell, a top-level cell, the parking callees); a fixture pins
them. What stays refused by decision is in the kernel's amendment of the day.

**What I learned.** A contract's row over `{ r | }` (`Record.copy`) is read at the caller's record
through the row's one entry: every slot of the caller maps to the same `.…` label, so anything keyed
by the label alone names one cell for all slots. `List.concat`'s `twice` and `Ref.modify`'s join of
`case` arms are precision gaps of a different kind (a walk that cannot tell loop iterations or arms
apart) and are left open. #3367 needs the layout to stop folding a handle's contents into its
type's deep level; no rule change fixes it.
