## 2026-12-17 10:15 CET — copy the lists the release specialiser walks, on master

**What I did**

- Brought #3011's two fixes to master, where the code is the same:
  `copyTail` copies the lists it walks before it appends to the module it
  copies into, and gives its new nodes the destination's position;
  `inlineSmallPass` copies the module body it walks before `smallOf` appends
  to it. `run/FieldCallSmallInItsModule` pins the second shape. The branch
  `ownership-v2-design-review` has the same two commits, with two fixtures
  that panic before the fix under v3's in-place release.

**What I learned**

- No program built with master's flags was found that panics: 0 of about
  1 160 corpus release builds and 0 of 1 600 generated programs. A compiler
  that moves a module's column on every append and poisons the old one trapped
  in `copyTail` in 409 of those corpus builds, so the reads of freed words
  were there; the allocator left the words as they were. #3012 holds the
  debt that the gates cannot see this class.
