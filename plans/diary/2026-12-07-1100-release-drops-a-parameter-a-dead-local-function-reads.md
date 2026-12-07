## 2026-12-07 11:00 CET — A release build dropped a parameter a dead local function read

**What I did**

- Fixed #2811: `--release` stopped with "`--release` renaming went wrong on `n2`" for a function
  whose local function captures a parameter and is never called.
- Cause: `Spec`'s parameter rule drops a parameter the solve proved constant and writes its reads
  as the literal, deciding by the counts from before the patch. The solve never walks a local
  function nothing calls, so the read inside it has no fact and the patch leaves it as a name. The
  parameter was gone from the function and `h` still read it. Not `Opt` (it never drops a
  `func_decl`) and not the renamer, which was right to refuse.
- Fix: after a statement is patched, `Spec.keepReadParams` takes a parameter back out of `drop`
  when the counts the patch left still show a read of it. Nothing in the renamer changed.
- Fixture `tests/corpus/run/ReleaseUnusedLocalCapture`, run in release by the second pass: a
  dead local function over a parameter, a second parameter, a nested pair, a chain of dead
  functions, a function parameter, and a live neighbour; plus a `let`, a pattern variable and a
  loop variable, which already worked. Red before the fix (the renamer error), green after.

**What I learned**

- The error came from `Spec`, not from the pass the issue guessed. The way to see it was to dump
  the nodes in the renamer's failure: the function's parameter list was empty.
- The same count decides the other parameter drops, so a read the solve cannot see is the
  question to ask of any rule that rests on counts from before a patch.
