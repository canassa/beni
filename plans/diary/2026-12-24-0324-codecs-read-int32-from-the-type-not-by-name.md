## 2026-12-24 03:24 CET — Codecs read Int32 from the type, not by name

**What I did**

- #3137, a fault from blind round LC on #2585. The safe beni stopped with an INTERNAL ERROR on a valid
  program: "checking `Main` read a fact of kind `types_find` about `Int32`, which its cache key does not
  cover". The guard was the type checker's covered-read check (`src/check/reads.zig`), not the ownership
  checker's.
- The cause: `src/check/Codec.zig` asked whether a type was core's `Int32` by looking `Int32` up by name.
  That lookup reads the module `Int32` whenever the build has it, also when no import of the module
  reaches it. `Int32` is not implicit core, so the key does not cover it.
- The fix: read the entry of the type at hand, as `Wire.zig` and `MutableTypes.zig` do. The key is not
  changed, because the read was spurious.
- Fixture: `run/JsonBesideUnimportedInt32`, three modules on the embedded `node`. It fails on the safe beni
  before the fix and passes after.

**What I learned**

- The fault is not about disk platforms. A disk platform is walked whole, so `platforms/node/Random.beni`
  puts `Random.Pcg` and `Int32` in the build. Any project with a module that imports `Int32` beside a
  module that derives a codec gets the same crash on the embedded platform.
- No stale answer was possible. The lookup's result was only compared with a type from the module's own
  cone, and when `Int32` is outside that cone no such type is `Int32`. A lookup by a fixed name is the
  shape to look for: it reads a module that the module being checked may not reach.
