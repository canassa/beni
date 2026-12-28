## 2026-12-17 09:50 CET — the release specialiser copies a list before it appends

**What I did**

- #3011: a ReleaseSafe beni panicked at `JsIr.zig` `data()` from `Spec.copyTail`
  on four of IE's accepted programs built `--release --ownership=v3
  --ownership-everywhere --lists-in-place`. `copyTail` (the `.tail_stmt` form of
  `inlineAt`) walked its statement list, and the `then`, `else` and block lists
  below it, through slices into the source module's `extra`. When the callee and
  the call are in one module the source is the destination, and every copied
  statement appends to that `extra`. When it moved, the rest of the list came
  from freed words. `copyTail` now copies its list into the arena first, as
  every other `Copy` path already did. Its new `if` and block nodes also take
  `c.posOf` instead of the source module's raw position.
- The class sweep found one more: `inlineSmallPass` walked a module's top-level
  list through a slice while `smallOf` of a function of the same module (a call
  through a record field) appended to it. It is copied first now.
- Fixtures: `run/TailInlineCopiesBranchesFirst{,Push}` (`.sanitize-lists-v3`,
  so the release part builds them in place; both panic on the old compiler),
  `run/FieldCallSmallInItsModule` (no shipped compiler panics on it; only a
  compiler that moves the column on every append does).

**What I learned**

- A temporary detector made the class visible: every `Mod.append`, `addNode`,
  `addName` and `addBytes` moves its column and poisons the old one. On master
  it trapped in `copyTail` in 409 of about 1 160 corpus release builds; the
  shipped compiler read the freed words as they were and printed the same
  code, so nothing failed. With both fixes it traps nowhere in 4 527 corpus
  builds (release, release in place, records in place) or in 1 518 generated
  programs built release in place.
- Poisoning only on a real growth catches nothing on master's corpus or on
  1 600 generated programs: the windows are real, but a growth lands in one
  only at sizes v3's in-place lowering happens to make. #3012 holds the
  debt: the gates cannot see this class.
- Master has both defects (the same code since `d5127befa7`; its own PR closes
  #3011); no program built with master's flags was found that panics.
