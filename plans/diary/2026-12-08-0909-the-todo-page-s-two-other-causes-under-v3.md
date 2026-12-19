## 2026-12-08 09:09 CET — the todo page's two other causes under v3

**What I did**

- Continued as the lane for the todo example's page on `browser-inline`, which v3
  refuses at `entry Main.update model.todos`.
- Rule 13 (*A message a command builds*) now counts a record's field slot of the message
  as `update`'s own, as it did a list; fact 2's check that no cell is at two places of the
  message counts each record once. Kernel §6 rule 13 amended. Fixture pair
  `browser/inline/CommandRecordsInPlace` (accepted, in place) and
  `CommandRecordsInPlaceLive` (one record sent at two places of a message: refused).
- Stopped without pushing: the page is still refused, for the two causes below.

**What I learned**

- Cause 3, found: in the message's layout a list of a schema's records
  (`List Todo.Type`) has no field slots. Its elements are one wide `var` entry
  (`#Loaded.0#Ok.0[*]`), while the model's layout has the slots
  (`.todos[*].done=`, `.id=`, `.title=`). `update` answers that one wide entry at the
  list and at each of the three slots, so `paramOwn` reads it as one cell at four places
  and `msgOwn` marks it kept. A smaller repro: a module with only `pub schema Todo`, a
  `Cmd.task (λ⊤ → Ok [ { … } ]) Loaded` and a push. Letting `msgOwn` accept `var` entries
  does not help, because of `paramOwn`. The fix is in the layout: a schema record under a
  message constructor should have the same slots the model's layout has.
- Cause 2: the decoded answer of `Http.request` reaches `update` through a function held in
  the `Expect` value. v3 reads that function as `outside`. It then runs `Schema.parse`
  with a schema value the call does not name (`Todos.list`, a combinator, handed through
  `send`'s parameter). Rule 14 knows only `S.schema ⊤` written at the call. A rule for HTTP
  needs v3 to follow a function stored in a value that a call answers, and to know whether
  a schema value it did not see built decodes to fresh cells (`via`, a default and a check
  can answer cells someone else holds). This is not one small rule.
- The gates lock was busy for most of the session: each build waited 20 to 60 minutes.
