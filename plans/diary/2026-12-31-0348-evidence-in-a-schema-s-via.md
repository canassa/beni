## 2026-12-31 03:48 CET — evidence in a schema's via

**What I did**

- #2602: a `where`-generic function called in a `via` panicked a safe compiler. The passes that
  move a reference's evidence to its call read value declarations only. They now read every
  declaration that holds code (`Bir.Decl.Kind.holdsCode`): `Elaborate.siteRows`,
  `Elaborate.Owner` and `Dispatch.instOwners`.
- A generic schema had two more defects in the same place. Its parameters were generalised while
  its `via` was solved, so one `l` could be a number and a `String`, and `==` on it was `===`.
  The variables now join the group's frame (`constrain/Decl.zig`, `joinFrame`), and a method of a
  schema's parameter is `missing_where_constraint`.
- Specs: `checker-v2.md` §13.1 and the new §40, `schema.md` §2 and §8. Skill: `schemas.md`.

**What I learned**

- The program of the issue is refused now, and that is right: its `add` writes its parameter, and
  the ownership checker refuses such a function as evidence outside a schema too.
- A probe with a generic schema found more than the issue's variants did. The wanted never reached
  the group's boundary, because its variable had the generalised rank from the start.
- A fixture for a binding group that holds the schema passed on `master` too: the group makes the
  function monomorphic, so no evidence is passed. I removed it.
