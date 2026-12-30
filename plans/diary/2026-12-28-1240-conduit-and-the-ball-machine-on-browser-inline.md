## 2026-12-28 12:40 CET — Conduit and the Ball machine on browser-inline

**What I did.** Moved the last two real programs on `browser-tea` to `browser-inline` as a test of
the ownership checker (#966, B6 and B7): `examples/conduit` by its `beni.json` (not one source line
changed), and the playground's Ball machine as a copy, `browser/inline/BallMachine`, which the sample
now installs from. Drove both with their `browser/tea/` steps under happy-dom on a local probe that
copies every write, against the old goldens. Classified every refusal, cut each false alarm to a
minimal program, and filed them: #3282–#3289, comments on #2589 and #2637. The inline pages are
pinned by their refusals (`_expected.sanitize-lists-refuses`) until the fix lanes clear them.

**What I learned.**
- Conduit: 47 refusals, none right. Three causes, each a natural Elm shape: another module's view
  used inside a `{ title, content }` record (#3282), `{ url | path = … }` in `Route.fromUrl` (#3283),
  and a command's message tagged by `Cmd.map` or a lambda (#3284).
- Ball machine: 114 refusals, 56 of them right. The checker found three real in-place hazards in
  natural code (a signal sharing a ball with the list, a ball moved before its old position is read,
  a ball pushed while the others read it). A fourth hazard, the page keeping the cell's world, is
  named by no message; it needs a hand-written deep copy.
- `browser-inline` itself is ready for both: no missing API, no wrong page (form only: `<!---->`
  markers), and two class-1 lowering limits on the Ball machine (#3289, #2637).
- A probe beni with `Session.enforce_ownership` forced off (never committed) is a cheap way to
  compare a refused port's pages with the old platform's.
