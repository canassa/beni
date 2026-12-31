## 2026-12-31 22:04 CET — A write from another module may not raise a cell

**What I did**

- #2126: a top-level cell's classes are fixed in its own module (§14.3 rule 3), but an
  importer copies them fresh, so `Ref.set Cell.cellR slow` from another module raised nothing
  the cell's module saw. Its reads stayed compiled as calls that cannot suspend, and the
  program printed `[object Object]` where it should have waited. The manager took option 1:
  refuse the importer's write.
- The interface now publishes a `cell` bit (bit 14 of a class word, format 27 → 28) on a class
  another module can write into a fixed class, as a `sync` demand when the fixed class does not suspend.
  `applyImported` turns it into a demand of
  kind `cell`, and `Sync` reports it as the new error `cell_rung_raised`, naming the cell, the
  rung and why.
- Only a place another module can write gets the demand (`EffectsBlock.writable`): below a
  function's parameter, below an argument of a type that holds a cell, a function or is
  foreign, and the application of a type that holds a cell. A record field of a plain value
  is a read, and a type variable carries no rung. The first version put the demand on every
  copy of a fixed class: it refused a worker program in `platform_test` and rewrote
  `check/good/EffectNominal`'s published rung.
- Fixtures: `check/bad/CellWriteFromAnotherModule` (the issue's program),
  `check/bad/CellWriteThroughSetter` (an exported setter), `run/CellHandlerFromAnotherModule`
  (a handler that does not wait, written from another module, accepted and run).

**What I learned**

- The demand is `sync` only. A `pure` one refused `browser/tea/BallMachine`: a nominal
  type has one class, so a fixed `Html Msg` view value shares the class of the impure machine its
  messages carry, which the view never calls. An impure function in a cell its module calls as
  pure stays accepted: #3527.
- The precision lost: a read of the cell joined, in the importer, with a function that may
  suspend is refused too (`if c then Ref.with Cell.cellR identity else slow`), because the
  join and a write share one class. A lambda around the read is accepted.
- The checker's rules tests refuse a hash map keyed by a type variable and a new reader of
  `has_function`: the walk uses an epoch colour of the store and `Effects.carries`.
- The reviewer found a hole the first `writable` left: a fixed value of a nominal type whose
  field is a function, `pub p : P = mk ⊤`. An importer took the function out by a pattern and
  called it with a callback that suspends, and the program printed `got [object Object]`. A
  nominal's one class is also its functions' parameters', which no step of the walk reaches, so
  an application of a type that holds a function is now writable itself
  (`check/bad/CellNominalFromAnotherModule`). The cost: a fixed parser value joined in an
  importer with a parser that suspends is refused.
