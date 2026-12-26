## 2026-12-26 18:06 CET — a cut call reads what its closure captures

**What I did.** Fixed #3234 (part of #2585). Under `browser-inline`, a hole whose value called a
recursive local function never refreshed when a model field the function captures changed. The write-set
walk (`src/writes/Writes.zig`, `applyClosure`) stops at a call it is already inside, or one past the
depth cap, or one whose arity is not the function's, and answered `Fresh` of the arguments alone. It now
answers `Fresh` of the arguments and of everything the closure captures (`freshUnentered`), as the
effect count of #3233 already did. Eight pages under `tests/corpus/browser/inline/`: the issue's
program, a recursive local function that answers markup, recursion through a top-level helper, a `For` row,
an attribute, a view `let`, a chain of
local functions past the depth cap (all seven red before), and two local functions that call each other
(green before, kept as a guard). A new generator, `bench/ownership-sweeps/gen/gen-rec.mjs`, writes
such pages for the sweeps: on 600 of them the base showed 341 stale pages against `browser-reference`, the head none.

**What I learned.** A cycle of local functions always has one call to a function bound after its
caller. The caller's environment holds nothing in that slot, so the walk reads the call as `Fresh` of
all the caller captures. Mutual recursion was therefore already conservative; only a function that
calls itself, or a call cut by the depth cap, lost the captures. A top-level function's cut is sound
with its arguments alone: its body reads the model only through them. No emit golden changed.
