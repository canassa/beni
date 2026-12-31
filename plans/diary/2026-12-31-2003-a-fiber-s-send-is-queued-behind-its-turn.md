## 2026-12-31 20:03 CET — a fiber's send is queued behind its turn

**What I did**

- Amended `browser-inline.md` §4 (#2861). It said that the reply of a body that may suspend is
  dispatched when the body sends it. It is queued behind the fiber's turn. The code does not change.
- Read the path in the code. `Inline.taskScope` gives `taskTurn` to `Task.onTurn`; `taskTurn` runs
  the drain through `eventEntry`, thus inside one `send`. A `send` that a fiber makes there finds
  `running` true and puts the message in the guard's queue, which is applied after the drain.
- Ran `browser/inline/DebouncedSearch` and `SyncCommandOrder` with an empty run-hash directory. Both
  pass, and their transcripts show the queued order.
- Looked in `skills/beni/` for the old statement. It is not there.

**What I learned**

- A turn is a drain, not one resumption of one fiber. In `SyncCommandOrder`'s `#fibers` click, the
  second body yields and resumes in the same drain, so its last line is logged before the first
  body's message is applied. A drain stops after 64 resumptions and continues in a macrotask.
- `browser-tea` is different: `boundary.md` §9.8.4 rule 1 dispatches a message when `send` is called.
