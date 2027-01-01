## 2026-12-30 22:32 CET — A refusal names the public function

**What I did.** #2448. A refusal whose cause is in a platform's private code named that code, for
example `Browser.Address.reload`. It now names the last declaration on the path from the program
that the program can name (`Browser.Navigation.reloadPage`), and the private one in a last
sentence. The rule is in `boundary.md` §9.1, *The name a refusal gives*. The realm check of kept
code and of kept siblings (`src/js/RealmCheck.zig`) finds the path over the kept edges, only when
it refuses. The purity walk of `prerender_impure` (`src/js/Lower.zig`) keeps the name with the
effect that it found.

**What I learned.**

- The two checks need two kinds of path. The realm check is about code that is kept, so any path
  over the kept edges is a reason. The purity check is about code that runs, so a shortest path over
  references could name a function that a handler only mentions. Its name must come from the walk
  itself.
- "Public" depends on the platform chain, not only on `pub`: a test platform that does not
  re-export `Browser.Navigation` gets its own `Probe.read` in the message, which is correct.
- A new fixture on the old `browser` platform needs a line in `tests/corpus/browser/ported.txt`.
  It is better to write it for `browser-inline`.
