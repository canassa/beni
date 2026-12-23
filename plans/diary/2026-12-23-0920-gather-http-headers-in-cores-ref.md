## 2026-12-23 09:20 CET — gather Http's headers in core's Ref

**What I did**

- `browser-base`'s `Http.headersFrom` built its dictionary of headers inside `Js.each`'s callback
  through a `Js.ref`. The ownership checker does not follow what a `Js.Ref` holds (#969), so both
  `Dict.update`s were refused `unknown`: two of the 33 refused writes on the real roots, and the only
  ones in a shipped platform. Once every build enforces (#2569), each would stop every build that loads
  `Http`.
- Rewrote it idiomatically: the first pass gathers the values in core's `Ref` (`Ref.update`, whose
  contents the checker follows), and the sorted dictionary is a `List.foldl` over the sorted names.
  Same behaviour; `dump --stage=ownership` of `browser-base` goes from 2 rejected to 0.
- A check test pins it on the one module, since the whole platform walks for seconds in a safe build.

**What I learned**

- A `dump` of a platform given as a directory on disk walks the platform from its sources (12 s for
  `browser-base` in a safe build); given by name, with the module's path, it reads the embedded platform
  and takes under a second. The gate's test uses the second form.
