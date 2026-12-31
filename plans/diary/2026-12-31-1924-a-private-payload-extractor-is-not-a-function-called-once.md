## 2026-12-31 19:24 CET — a private payload extractor is not a function called once

**What I did**

- Took #2778: the check in `Lower.inlineEnd` knows a body by its declaration and its entry, and
  the issue asked if `inline_open`, `function_depth` and `decl_index` can differ for one key.
- Found a program where `inline_open` differs: a payload extractor (`via`) that is not `pub` and a
  function that call each other. A safe compiler panicked.
- Found a worse one with no panic: an extractor that one other function calls. A release build wrote
  its body there only, and the page stopped with a `ReferenceError`.
- The fix: `Lower.markUnshown` lists each declaration that is used where no BIR shows it.
  `findInlines` and the pass for unread results had two lists, and only the second knew the
  extractors (#1806). They share one now.
- The comparison of old and new bytes over the corpus found a second one of the kind: `core/Ref`'s
  `stale`. `findInlines` knew only `core/List`'s values that the emitter calls. A program that
  also hands `Ref.with` on stopped with a `ReferenceError` and not with Ref's defect. The shared list
  covers it (`run/RefStaleReadWithHandedOn`).
- Added assertions for the three inputs, and two pages, `browser/inline/PrivateViaCalledOnce` and
  `PrivateViaCallCycle`.

**What I learned**

- A candidate has one caller, so the open bodies are a chain of callers. The chain can close only
  when reachability keeps the cycle for a use that `findInlines` does not see. The question "can
  this input differ" was thus the question "does reachability know a use that `findInlines` does
  not", and comparing the two lists of edges found the defect.
- A byte comparison is a search tool too: three builds that changed and should not have were the
  second defect.
- A fixture that must overflow the stack needs a recursion that can return. The release build drops
  a pure call that never returns when nothing needs its value.
