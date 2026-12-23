## 2026-12-23 15:20 CET — key an ownership run on the walk digest of each edge

**What I did.** Lane cut372, for #2718. A run that checks ownership keyed each module on the key of
each import (the transitive recipe), so a comment in one module walked every module above it again.
Now it keys a module on the cutoff key of a plain build and the **walk digest** of each edge
(`Key.finishWalked`, kernel §7.1 rule 1 amended, `fast-compiler.md` §8 amended). A walk digest is an
inductive hash, beside the dependency digest, of what another module's walk can read of a module: the
declarations that it can reach (each value, schema and vocabulary row, and each type that one of these
or the interface names), with no position; their contracts and the layouts those name; the provenance;
the schema plan as `Applied` and `SchemaGraph` read it; and the walk digest of each edge.
`own/Surface.zig` holds the list. In a safe build every read of another module's BIR goes through a
`Surface.View`, which panics on an instruction, a declaration or a constructor that the digest did not
hash; the gates' corpus ran with no panic. On `examples/conduit` (ReleaseFast, `--ownership-everywhere`,
azathoth, median of 9) a comment in `Api` went from 67 ms and 15 modules checked to 55 ms and 2.
Merged locally into #3121, 8 of that branch's failing cache and build tests remain (28 at cd0e5efe2b),
none of them from the key; #3122 lists them.

**What I learned.** A first digest over every declaration made a private type added to a leaf walk its
importers again, and the key in use as the plan's term made a private conversion do the same: precision
comes from hashing what a reader reads (a bound such as a table's length is not a read), and the guard is
what makes that safe to claim. The contract tables are indexed by declaration, so an index stays part of
the digest: a declaration inserted before others moves them, and that is correct, because an importer's
block names another module's declarations by index.

A view in the frame of `Frame.call` widened each level of the walk's recursion by a few hundred bytes,
and `run/WideIdiv`'s 4095-term chain overflowed the checker's 64 MiB stack in a safe build. The gates did
not see it, because they never walk that fixture; the dumps over every corpus root did. Mutation runs
show that the new scenarios catch a stale verdict through term (a) alone: dropping (b) or (e) leaves them
green, so the guard, not a test, holds those two terms for now (#3124).

Five fresh reviewers in a row: the first three found the plan-only types, a parameter's name readable
through a view, and unpoisoned ranges; the fourth a docs sentence; the fifth a quadratic scan in
`reachOf` (each interface type ref against every declaration), 730 ms against the base's 183 ms on a
module of 8 000 public types, gone with a sorted lookup. A digest paid on every warm build has to be
measured at size, not only on the corpus.
