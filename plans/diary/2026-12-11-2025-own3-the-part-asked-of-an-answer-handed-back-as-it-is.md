## 2026-12-11 20:25 CET — own3: the part asked of an answer handed back as it is

**What I did**

The last v3 refusal of Bike Wars on `browser-inline` (#2958): `stepGame` answered `explosions[*]` as
`twice`, so the entry refused `update`'s write of `model.explosions[*].ticksLeft`.

- **The cause.** Not `Bike.update`'s answer: `step es d = List.append (List.filterMap [ Just { … } ] identity) es`
  alone gives it. `identity` is `a → a`, one wide entry. When the caller asked a part of
  `filterMap`'s answer below `Maybe b`'s argument (the `size` slot of the new record),
  `Frame.answerSrcs` read `identity`'s wide parameter source as every cell below the place it was
  handed: both slots of the record at each slot. One record at the slots of two fields is one cell at
  two places of a summary location, so `filterMap`'s answer was not linear, `List.append`'s arguments
  were not apart, and every element was `twice`. `λy → y` in place of `identity` gave no `twice`.
  The program is safe: each record is at one place of the list.
- **The rule** (kernel §3.4, *The part asked*). A known function whose result location answers its
  own wide parameter location at the same location, as it is (`Src.same_place`), with no cast, whose
  instance at the call reads both as one type (`instanceReadsSame`), is `λy → y` at that instance to
  its holder: the part asked of its answer is the part handed at the same labels (`partAsked`), read as
  any part of an argument. A question of every part, and a holder entry off the path, read as before.
- `run/IdentityPartAsked` (accepted now, same output in place) and its live twin
  `run/IdentityPartAskedLive` (one record at two places of the appended list; refused before and
  after).
- Bike Wars from master on the branch: the branch's `browser-inline` cannot build it yet (no run-time
  markup value before master's ports), so it was built from a merge of `origin/master` into the head,
  exported to a scratch directory and never committed: v3 accepts all 75 demands, and the page
  shows master's golden (`tests/corpus/browser/inline/BikeWars`) as shipped, shipped `--release`,
  copying, sanitised, in place and in place `--release`.

**Evidence**

- `zig build gates` exit 0 (a first run failed on a `.beni-cache` my own build of a fixture left in
  `tests/corpus/run`, and on a wrong golden of the live twin).
- v3 dumps of all 3 318 ownership roots, the head against 25fe90cded: 0 accepted to refused; 2 refused
  to accepted, both Bike Wars' `Main.beni` 12:5 (`examples/bike-wars`, `browser/tea/BikeWars`); no
  other dump changed by one byte, contracts included; the two new fixtures.
- Ledger of the real roots: 1 603 demands, 33 refused, to 1 603 and 32 (the Bike Wars line).
- Sweeps, `--mode=both`, on the head's compiler: the 700 `browser/inline` pages (596 SAME, 55
  REFUSED, 46 BOTHFAIL, 3 PLAINFAIL of pages whose sources the copy does not carry), `handed-back`
  (2 592 REFUSED), `function-values` (374 SAME, 1 586 REFUSED), `dicts` (971 SAME, 6 193 REFUSED): no
  TRAP, DIFF or SH fault.
- One adversarial reviewer, about 75 programs in live/dead twins (a user's `a → a`, `pick`, a
  `case`, generic tuples, nested `Maybe`, records held in a `Ref`, a closure or two holders,
  `Maybe.map`, `Dict.map`, `List.foldl`, user holders): no live program accepted, every accepted
  program the same in place. Not covered: a generic function that casts, which user code cannot
  write (`Js` is a platform module); the rule requires no cast.

**What I learned**

- A wide parameter answered as it is lost the caller's suffix in two places: the call map gives
  `Loc.all` for a wide entry, so `answerPart` named no part, and `partBelow` clears the labels it is
  handed. The part asked has to be rebuilt from the answer entry and the suffix.
- `sweep` runners pass only a project's top-level `.beni` files: a project with modules in
  subdirectories (Bike Wars' `Math/Vector2`) fails as PLAINFAIL. Build such a project by hand with
  `--root=.`.
- The branch's `browser-inline` cannot build Bike Wars until the next master merge; a merge tree
  exported to scratch is enough to check a page against master's golden.
