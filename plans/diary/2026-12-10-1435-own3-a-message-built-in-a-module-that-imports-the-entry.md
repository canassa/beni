## 2026-12-10 14:35 CET — own3: a message built in a module that imports the entry

**What I did**

- Fixed #2863, a soundness hole of the ownership checker v3 that code reader CR27 found. Rule 13,
  *A message a command builds*, lets `update` write a list or a record's field slot of its message
  in place when only the program's own commands build that constructor. Fact 1 said that no other
  module can name the constructors, "since one that imports the entry's module is not imported by
  it". The code (`Frame.msgOwn`) checked only that `update` and the message type belong to the
  module that builds the program's record. When `App` builds the record in a `pub program` and
  `Main` imports `App`, `Main` can build `App.Got model.a` in the subscription (or the browser-tea
  `view`) that it passes in, and no walk of `App` sees that construction.
- Dated it on the commits and their parents: the list form came with `cmdBuilt` (9209996824; its
  parent refuses all three programs), and the record form came with the record field slot of the
  message (524784ba68; its parent refuses it).
- Rewrote fact 1 in the kernel before the code. The fact now needs a module that no module of the
  build imports, in a build that is not `--library` for it. Then every other module is one that
  the entry's module imports, and fact 4 reads each such module's published `keeps_messages`.
  Whether a module is imported is a fact of the module graph, so it is now a term of the module's
  v3 cache key (§7.1 item 2). The code is `Graph.isImported`, `Options.imported` and one test in
  `msgOwn`.
- Audited the class: each premise of rules 13 and 14 that is checked in one module but claimed
  for the program. Facts 2 (every construction is a send), 3 (no decoder) and 4 (no function
  keeps a message) had the same gap, and one fix closes all of them. I proved fact 4's form with
  a new program: `Main` hands in the function `Cmd.map` is given, the model holds it, and it keeps
  the message in a `Ref`. It trapped before the fix. The model facts, a second record that names
  `update`, a direct call of `update`, the decoding runs of rule 14 and a constant read once are
  all judged by contracts or by facts of one call, and so they do not depend on which module asks.
- Fixtures: `browser/inline/ImportedEntry{Sub,Record,Keeper}` and `browser/tea/ImportedEntryView`,
  each a live page that is refused and a dead twin that is accepted and runs in place. Each dead
  twin builds the record in the module that no module imports, and that module imports a module of
  its own.
- Evidence: the gates pass; the 1 166 programs of CR27's regression list give the same verdicts
  as at CR27 (0 faults); every `browser/inline` page and every `browser/tea` page has no new fault
  (`ShowAndBranches` and `ShowIdentityWrites` trap on browser-tea before and after, #2530); an
  adversarial reviewer built 14 probe pairs and found no other way in.

**What I learned**

- "No other module can name it" is a claim about the importers, and a module walk sees only its
  imports. A fact about importers must be a fact of the graph, and it must be in the key, or the
  cache can give a block that was walked when nothing imported the module.
- CR27's dead twins copy at the construction in `Main` and are now refused. That is the same
  verdict as for a program of one module that builds the message in a subscription: fact 2 reads
  the site of the construction, not what it holds. No real root changed (dumps of all 3 090 roots
  and the ledger are the same, except the four new live pages).
