## 2026-12-03 17:28 CET — each reader of a too-deep type notes its own depth

**What I did**

- Answered the second review pass on pull request #2722 (issue #2124). It
  had two findings, and the two were right.
- First finding: the design text said that a reader of a whole type runs
  out of depth only where the new P2 reader does. That was not exact. The
  P2 reader had no list for key-kind issues, so it shared an expansion
  that the other readers read again. I could not make a program where this
  left a hole with no message: a key-kind issue has its own message, and in
  my probes a second application over a schema endpoint did not expand
  again. But the rule must not rest on that argument. Now each reader that drops a too-deep reading
  notes it at the declaration (`Context.noteDeepReading`), and the P2
  reader has a list of its own that it discards.
- Second finding: is a message from a hole possible in an importer? Yes.
  A worker message type that holds a type of a different module, with a
  private constructor too deep to read, got WORKER MESSAGE NOT
  SERIALIZABLE in the importer, after the depth message in the module of
  the type. `Wire` now says nothing about an `err` when a dependency
  reported an error, and it refuses the `err` when none did.
- Added the scenario "worker Wire says nothing about a type that its module
  reported as too deep to read". It is red with the `Wire` change set
  aside (2 messages for 1).
- Compared the new build with the build of the round before on 28 forms at
  250, 256 and 260 levels: the 84 runs are equal byte for byte.

**What I learned**

- I wrote "a later reader runs out of depth only where this one does" as
  a fact, and two reviewers found the hole in it in minutes. A claim that
  two readers do the same work needs the same configuration in the two
  readers, field by field: the memo, the list for key-kind issues, the
  schema lookup. When a local check is cheap, make the check and do not
  write the proof.
- `Wire` reads the constructors of types of other modules from their BIR.
  So a hole in one module can make a message in a different module. A
  search for the readers of a too-deep type must include the readers that
  read across modules.
- `Module.Input.dependency_errors` says that some dependency reported an
  error. It is the right test for "this `err` has its message in another
  module": nothing is built in that state, and with no error anywhere the
  refusal stays as the backstop.
- The first gates run of this session wrote a perf result while I changed
  files below it. I ran it again on the final tree. Do not edit the tree
  while a job that builds from it runs.
