## 2026-12-27 04:51 CET — A generic `?`'s failure, and call fusion in batches

**What I did**

- #3253 and #2596 are one defect. `?` returns the failure it tested unchanged at the function's result
  type, and fact 3's declared-type filter keeps that safe by putting the `?`'s subject type in the wild
  set. When the subject's type holds a type variable (a generic top-level function, or a local function
  that is generalised), there is no closed type to put there: the failure was made at the caller's
  `Result String Int` and leaves at `Result String (List String)`, and the caller's binding of that type
  filtered it out. `--release` then read a local as `undefined` in the `Err` arm, or dropped the `Ok`'s
  tag and the caller's `case`. Now the type-key artifact carries two bits (`generic_tries`: a generic
  `?` on a `Maybe`, on a `Result`), made for every module checked aloud, and the merge makes every
  application of that type wild (`RepKeys.genericTry`). The cache section is format 4, and an artifact
  with no key but a bit is no longer written as an empty section (the reviewer found it: a platform's or
  `core`'s module keys nothing, so a warm build lost the bit).
- Fixtures, red before: `run/GenericTryErrorType` (the three shapes of blindTB), `run/LocalTryAnswerType`
  (#2596's and a local in a local), `run/GenericTryAcrossModules`. `run/GenericTrySuccessType` (generic
  success type, `Maybe`, a generic calling a generic, `Result.andThen`) was green before and is coverage.
  `run/GenericTryInPlatform` (the `?` in a test platform), `repkeys/GenericTry` (the wild set), and a
  `cache_test.zig` case for the warm build.
- The second reviewer found one more hole of the same kind: only a keyed (application) module puts a
  closed `?` subject in the wild set, so a platform's `conv : Result String Int → Result String (List
  String)` still lost the failure. In a module that is not keyed every `?` now sets its bit
  (`run/ClosedTryInPlatform`). The third reviewer found nothing.
- #3254 was `Spec.fuseCalls`: it counted the whole program again after each function it wrote, and asked
  again every function it had declined. It now writes in batches, one count each (`fuseBatch`), with
  `inlineBatch`'s rule for what waits. 120 copies of the two-`?` program: 24.7 s and 12.4 GB → 0.07 s and
  137 MB (ReleaseFast); the outputs I compared are byte for byte the same. A `test-perf` scenario pins it.
- #3163 does not share the cause: the chain's time is in `inlineOnce` (4.6 s of the 400-link chain with a
  ReleaseSafe beni), not in `fuseCalls`.
- `bench/ownership-sweeps/generic-tries.mjs`: random generic `Result`/`Maybe` functions under `?` and
  `case` in four places, five routes and five callers. Locally, 80 programs: 22 RIPCRASH or RIPDIFF on
  the base, 80 SAME after. On GitHub's runners, 5 800 programs (generic-tries, t7, t8, t7 pages) and then
  4 500 generic-tries programs: no RIPDIFF, RIPCRASH or SLOW, and ReleaseSafe and ReleaseFast agree on
  every verdict. The first sweep's 154 PLAINFAIL were the generator's: its `Lib` named an alias it did
  not declare.

**What I learned**

- A wild-set rule that names "the subject's type" silently assumes the type is closed. Anything that
  returns a value at another type than the one it was made at needs the closed types of both sides, and
  a type variable has none in the module that holds it.
- A module that keys nothing cannot name even a closed type, so a rule that keys a subject must say
  what it does in `core` and the platforms.
- `--self-profile` has one `specialise` event; timing each step of `Spec.run` with a throwaway clock found
  the pass at once where `perf` could not run (the host forbids it).
