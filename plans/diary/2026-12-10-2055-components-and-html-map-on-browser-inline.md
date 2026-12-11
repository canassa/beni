## 2026-12-10 20:55 CET — components and Html.map on browser-inline

**What I did.** Slice A3 of `plans/966-port.md` (#2788). Another module's markup that its pieces
cannot write — shown at more than one place, holding a `For`, a `Show`, a component, a
`Maybe` or list of markup or another module's markup, or handed a computed argument — is now a
component: its module's own kind (A1's markup value), one instance per place, shown by a value
hole. The pre-pass decides it (`Emit.findViewPieces`, `componentRoot`, `heldArguments`), so
the root is simply not consumed and its declaration stays code. Component tags are value holes
of their call, in the page, in a row and in an arm; a `For` in a block is written by the block's
`set` with `forRows`, its rows' `make` handed the dispatcher the instance keeps as `d`.
Constructors are pure and total (#2686); `Html.map` in a branch arm's markup is a value (#2869).
14 of the 17 pages moved, every one with the old transcript but for form; 8 new pages each
match `browser-tea`'s transcript of the same source.

**What I learned.**
- A1 wrote every value hole back on every key, for controls in blocks. That made a component run
  at every message (`VerifyQuietComponent` logged on `other`). A block's events all go through
  the dispatcher, so only dispatched messages need the write-back; a listener of the page's own
  markup cannot edit a control a block shows. `HelperSkip` now logs fewer lines, closer to
  `browser-tea`.
- To check a new page against `browser-tea`, copy it under `browser/tea/` with a temporary
  ledger line `blocked A3` (a `moved` line needs the target's golden to exist), bless with
  `-Dno-v2-parity`, compare after form-only normalisation, then delete the copies.
- Bike Wars now stops at `translucentRect` (a markup `let` in a list a local function
  returns) and its `update` of another module: B5's.
