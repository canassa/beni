## 2026-12-31 10:50 CET — The inline view is appended last

**What I did**

- #2676: `browser-inline` put a `view`'s markup in the page and then computed its holes, so a throw
  in the first pass left the half-built page. The view is now made apart from the page and appended
  after the first pass and the title, before `init`'s command and the subscriptions
  (`browser-inline.md` §8.2, *The view is appended last*).
- Three shapes needed it: one element (parsed in `root.cloneNode()`), several top-level nodes
  (`mountAll` moved to the end), and a branch or a value that is the whole `view` (its state starts
  in a fragment, `mountHeld`). `DefectInMount` has `browser-tea`'s transcripts;
  `DefectInMountNodes`, `DefectInMountArm` and `DefectInMountTitle` pin the others.
- The page driver now builds an `innerHTML` string with parse5 too, as it did an
  `insertAdjacentHTML` string, and the template oracle reads the new shape.
- #3473: a prerendering build's fresh mount (`take`) still appends first.

**What I learned**

- `box.innerHTML = s` is about 18 B brotli shorter than `box.insertAdjacentHTML("beforeend", s)`, and
  that pays for most of the copy and the append: the empty mounted page is 273 → 277 B.
- A custom element that the parser makes out of the page is not upgraded until it enters the page, so
  a detached first pass needs `importNode` for it.
- Conduit's brotli size moved by 142 B for 58 raw bytes. With the short names normalised it is 11 B,
  and four bytes of padding alone move it by 120 B. Read a delta on a large file with a control.
