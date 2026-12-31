## 2026-12-30 22:58 CET — Http sends bytes

**What I did**

- Added `Http.bytesBody` and `Http.bytesPart` (#2454) and their contract, `boundary.md` §9.8.12 (h).
  Both copy the buffer with `Binary.copy` when they are called, so a body is a value: a later write or
  transfer changes nothing that is sent. A buffer that cannot be copied is `BadRequest (UnreadableBytes
  error)`, reported by the request, as `jsonBody`'s issues are.
- The page driver's fetch log shows the bytes that a server would receive, read from the DOM's own
  encoding of the request. `browser/tea/HttpBytes` and `browser/inline/HttpBytes` have one transcript, in
  happy-dom and in Chrome.
- Two choices wait for the owner's answer: the copy when the body is made, and no filename argument.

**What I learned**

- `Http.expectBytes` (#1887) is not on master, though #2467 describes it "as built". There was no rule
  for received bytes to copy from.
- The hosts are silent where beni must not be: the Fetch standard reads a detached buffer as no bytes, and
  the File API replaces a `Blob` type outside printable ASCII with the empty one. Both are tests of a
  value before anything is sent.
- A new constructor of `Http.Problem` breaks each program that matches all of them; in the tree that was
  three fixtures.
- `skills/beni/references/platforms.md` is at its limit of 299 lines. New text goes in another topic.
