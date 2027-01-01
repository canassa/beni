## 2027-01-01 01:46 CET — A call another module may make impure is kept

**What I did.** Closed #3527. A fixed class's rung is its module's, and a write from another module
of an impure function into it (a platform cell behind a setter) left it `pure` there, so
`--release` dropped a call through it whose value nothing read: `run/CellImpureFromAnotherModule`
printed `4` in development and `0` in release on master. `EffectPlan.hold` now marks every
`pure` fixed class a `pub` summary has or flows into, and every `pure` class it reaches, as
held; the interface carries the mark (format 30, after #2126's 29) so an importer's copy is held too, and a call
through a held class is kept by the release optimiser (`Dispatch.EffectSite.held`, dispatch
cache format 19). Spec: `transparent-effects-proposal.md` §14.3 rule 3, amended 2027-01-01.

**What I learned.**
- A `pure` demand would refuse `browser/tea/BallMachine` (#3529's finding), so the mark is no
  demand. My first version folded it into `EffectSite.impure`, and that refused
  `browser/prerender/Titles` with `prerender_impure`: `impure` has readers that refuse. The
  mark is its own bit, read only where the release optimiser keeps a binding.
- Core's cells (`Ref`, `Deferred`, `Dict` in a `Ref`) already publish their contents
  `impure` through the erasure of their `foreign`s, so only a `Js` cell of core or a platform,
  or a getter of one, showed the drop. No `emit/` golden moved.
