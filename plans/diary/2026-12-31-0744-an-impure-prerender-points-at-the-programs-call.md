## 2026-12-31 07:44 CET — An impure prerender points at the program's call

**What I did.** The owner's answer on #2448 (`refusal-public-name-q2`): `prerender_impure` points
where the developer can act, and names the platform's code. An effect or a constant's read in a
platform's module was reported in the platform's file, for example `Gpu.available` in
`Gpu/Engine.beni`. The purity walk (`src/js/Lower.zig`) now also keeps the last code of the
program on its path (`At.call`), and the refusal is there. `prerender.md` §3.1 has the amendment;
`boundary.md` §9.1, `workers.md` §4 and `browser-capability-base.md` agree with it.

**What I learned.**

- A platform's module cannot import the program's, so a path leaves the program once. One field,
  set where the walk crosses, is sufficient, and a cached verdict of a platform's declaration has none.
- The span took over a part of the message. Where the last name on the path was the program's own
  `view`, "`Main.view`, which it reaches" said nothing, so the message says "this" there and the last
  sentence names the private code. A dot-call of a private module's type is the shape that shows it.
- A message that says "this value" is correct only while the span is at the value.
