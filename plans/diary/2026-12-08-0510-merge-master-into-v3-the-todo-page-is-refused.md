## 2026-12-08 05:10 CET — merge master into v3: the todo page is refused

**What I did**

- Merged `origin/master` (the #966 port plan, the port ledger, the pages moved to
  `browser/inline/`, the chat and todo pages on `browser-inline`, the release fix for a
  parameter a dead local function reads) into the ownership v3 branch. The one conflict,
  `tests/blackbox/ownership-v2-known.txt`, keeps both sides' lines.
- The port ledger refused the 17 v3 pages this branch added under `browser/tea/` and
  `browser/dom/`: each has a line now, `blocked C3`.
- On this branch `browser-inline` is judged by v3, so the todo example's page is now built
  under v3, and v3 refuses it: `entry Main.update model.todos` at `src/Main.beni:454:5`,
  "the runtime does not hand this as the function's own". The page is safe: the list it
  pushes onto comes from a decoded HTTP answer, `List.map` or `List.filter`.
- Found and fixed one cause: fact 4 of *A message a command builds* (`Mod.keepsMessages`)
  compared a lambda's parameter count with its contract's arity, which counts the captures
  too, so any capturing lambda (`save todo = Cmd.task (λ⊤ → … todo.id …) Changed`) counted
  as a keeper and the rule stopped for the whole module. Kernel §6 rule 13 fact 4 amended;
  fixture pair `browser/inline/CommandCapturesField` (accepted, in place) and
  `CommandCapturesFieldLive` (a `Cmd.map` function that keeps the message in a cell:
  refused).
- Stopped there, as the brief says for a fix that is not small. Not pushed.

**What I learned**

- After that fix, the todo page is still refused for two more causes. The answer of
  `Http.request` is `outside` in v3's contracts, so `Loaded`, `Added` and `Changed` are not
  "built by a command" (fact 2). That needs a rule for a decoding run inside `Http`, like
  §6 rule 14's for `Schema.parse`. With every request replaced by a literal, the page is
  still refused, for a cause in the model's `own` analysis not yet found.
- A probe that removes `subscriptions` must keep `import Sub`: four of my first probes
  were compile errors read as "accepted".
