## 2026-12-08 10:46 CET — own3: a schema's record in a message has the model's slots

**What I did**

- Worked #2839, one of the two causes that make v3 refuse the todo example's page on
  `browser-inline` (branch `own3-int266`).
- The cause: v3's place graph (`own2/Groups.zig`, `Adapter.applied`) read a schema's
  `Type` or `Encoded`, named in a type a declaration writes (`Loaded (Result E (List
  Todo.Type))`), as a `var` place, because the endpoint has no annotation. The type
  store gives the same type the record's fields. So the message's rows were one wide entry
  where the model had `.todos[*].done=`, `.id=`, `.title=`.
- The fix: read a record endpoint from the plan term the checker expands it by
  (`schemaRoot`, `ofSchema`, `ofPlanTerm`). Only v3 gives the adapter the module graph, so
  v2 is unchanged. Kernel §4.1, *A schema's record*. Fixture pair
  `browser/inline/CommandSchemaRecords` (accepted, in place) and
  `CommandSchemaRecordsLive` (one record at two places of the message's list: refused).
- Evidence: v3 dumps of all 3 049 roots before and after: 4 demands move from refused to
  accepted (the new fixture, `run/SchemaTypeConstructorArgument`), none the other way. The
  ledger of the real roots is unchanged (1 606 demands, 48 refused). The 494
  `browser/inline` pages under the sweep oracle, `--mode=both`: 460 SAME, 33 REFUSED, 1
  PLAINFAIL (TodoPage, which has its sources elsewhere), 0 faults. One adversarial reviewer:
  58 live and dead pairs, no unsafe program accepted.

**What I learned**

- With every request of the todo page replaced by a literal, the page is now accepted. What
  is left is the HTTP decode (#2840).
- The same gap was in `Maybe`, tuples, `Result` of a record alias and `Dict` values around
  a schema's record; one fix covers them, since they all go through `applied`.
- A record schema that names itself is refused by the type check (a recursive alias), so the
  guard against a self-naming endpoint cannot be reached today.
