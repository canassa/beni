## 2026-12-31 13:58 CET — an applied constructor calls its handler

**What I did**

- #2687: on `browser-inline`, an event of another module's markup such as `onClick={Go 1}` now calls
  the handler of its constructor. Before, it made the message and sent it to the program's
  dispatcher. The root evaluates the arguments at the event, inside the dispatch guard, as before.
- A dispatcher that only roots need now holds only the keys that those roots can send.
- #3484, a defect that I found on the way: an event of a constructor alone, whose payload `update`
  splits (`Set True → …`), ran the write pass of the wrong key, and the page showed an old value.
- Markup interface 1.55. New pages: `PieceHandlerApplied`, `PieceHandlerQueued`,
  `PieceHandlerSplit`; a new release golden.
- I compared the output of the old and the new compiler for 428 projects. 13 changed: −1472 raw and
  −183 brotli bytes in release. `browser/inline/PieceHandler` grew by 22 brotli bytes (−12 raw).

**What I learned**

- A page that keeps its dispatcher for another reason got larger when the root was handed a second
  copy of a handler. The program now hands the root the named handler that the dispatcher has.
- The page fuzzer compares with `browser-reference`. A control that the user can edit
  and whose element has no event for that edit differs there, a known limit (#2857). So a fixture
  with such a control fails its value fuzz.
