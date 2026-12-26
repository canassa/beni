## 2026-12-23 09:20 CET — build Http's headers with two folds the checker reads

**What I did**

- `browser-base`'s `Http.headersFrom` built its dictionary of headers inside `Js.each`'s callback
  through a `Js.ref`. The ownership checker does not follow what a `Js.Ref` holds (#969), so both
  `Dict.update`s were refused `unknown`: two of the 33 refused writes on the real roots, and the only
  ones in a shipped platform. Once every build enforces (#2569), each would stop every build that loads
  `Http`.
- Rewrote it idiomatically: `Array.from` of the host's `Headers` as a list of pairs, one fold that joins
  the values of a name seen twice, and one fold over the names the host sorted. No cell, no copy. Same
  behaviour; a `List.sort` of the keys cost 2.4 kB raw in the release Http pages, so the host sorts as before;
  `dump --stage=ownership` of `browser-base` goes from 2 rejected to 0.
- A first version kept the cell as core's `Ref`. The review pointed out that a `Js.Ref` that does not
  escape compiles to a `let` (`backend.md` §4) while core's `Ref` is a heap cell and pulled `Ref` into
  every page that uses `Http`; the folds need neither.
- A check test pins it on the one module, since the whole platform walks for seconds in a safe build.

**What I learned**

- A `dump` given a platform module's path compiles the file on disk with the rest of the platform
  embedded (`SourceStore` keeps the on-disk bytes for that path), so it takes under a second; given the
  platform's directory, it walks the whole platform from disk (12 s for `browser-base` in a safe build).
