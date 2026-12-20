## 2026-12-20 18:50 CET — an alias over a variable no longer panics a field read (#3045)

**What I did.** `type alias M = f` reported `unbound_type_variable` and kept `f` as a
variable, so the alias's expansion was a flex nothing could bind. A field read of a
value annotated `M` put its row on the alias's root, and `Decide.attach` read `.flex`
out of an `alias` (panic in ReleaseSafe, segfault in ReleaseFast). Two changes:

- `Lower` now lowers a type variable that no parameter of the declaration binds to the
  `error` instruction an unresolved type name is, so the checker reads `err`, which
  absorbs (`checker-v2.md` §12.2, *amended 2026-12-20*).
- `Decide.attach`, `begin`'s test, `lowerDependants`' owner rank and the `equatable`
  reopen test take the variable an alias resolves to. An alias over an *argument* variable
  (`type alias Id a = a`, `(idf y).x` with `y` inferred) is a legal, well-typed shape, and
  it panicked too: `.0`, `${…}`, `?` and a nested read on it.

A sweep of 24 alias bodies (unbound variable in each position, missing type, wrong
arity, cycles, duplicate field, wrong use arity, controls) by 32 reading operations plus
13 on an alias over a variable, 770 programs: 16 panics before, 0 after, and the other
diagnostics byte for byte the same. Seven corpus fixtures, each of which panicked before.

**What I learned.** The sweep's panics were never in a function parameter (a rigid) but
in a top-level value with an annotation and in a call's result, where the receiver's
type is an instance of the alias. The design text already said an alias whose expansion
is a variable is a state (`Decide.reopen`'s comment, `Resolve.step`'s flex arm); one
reader, `attach`, had not been told.
