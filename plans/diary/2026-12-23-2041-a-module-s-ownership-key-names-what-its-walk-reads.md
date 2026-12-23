## 2026-12-23 20:41 CET — A module's ownership key names what its walk reads

**What I did**

- I fixed #3122's eight failures on #3121.
  - A module's ownership key now names the markup settings only where the walk can read them. That is a platform module, one that reaches a platform, the vocabulary module, a module that writes markup, or a module that builds a record with a `view` field.
  - `records` and `library` are now bits in the block, not key terms.
  - A module that is not walked because an import has an error is stored with an `unwalked` block.
- Layouts that repeat another layout under one label are written as a tail. A chain of nested records at depths 20 and 40 now gives 25 kB and 61 kB (2.4 times). Before, it gave 44 kB and 140 kB.
- `WideIdiv` is blessed at the nesting cap. The convention tests judge `Top` again.
- Two fresh reviews found three defects, all now fixed:
  - a module with a `view` record and no platform import crashed a cold page build;
  - core emit rows were read by a run that enforces records;
  - a hand-made block could expand its tails far past its size.

**What I learned**

- A lowering that finds a program by a record's shape, and not by its type, reads the chain in a module that imports nothing of the platform. The key has to follow the shape.
- Taking a term out of a key also removes every guard that the term gave as a side effect. Here, the pack maker's rule that a records run never finds a row depended on the `records=` term.
