## 2026-12-31 17:29 CET — Zorg, Ref.with done, and a day of false refusals

**What I did** (manager, 2026-12-30 and 31)

- Moved the build to Zorg zorg.15 (#3365): gates with nothing changed 672 → 274 s; the tests' beni stays self-hosted ReleaseSafe; LLVM for shipped builds and timings.
- Finished the `Ref.with` change: R4 deleted the cell machinery (#3412, `src/own` −8 004 lines) and closed #981. The Ball machine runs on browser-inline with no refusals (#3290).
- Landed the checklist audits: per-stage 1×→8× growth gates and threshold tests (#3411); the red `test-perf` scenarios attributed, none to Zorg (#3419).
- Soundness: a read of a value with a `where` clause and no parameters now counts as a call for effects (#3377), is not memoised when its body is not pure (#3428), runs its body once per read when it answers a function (#3441), and is charged at method, operator and evidence sites (#3447).
- False refusals of safe code removed, each with a sweep and an oracle: #3385, #3424, #3432, #3446, #3448, #3452, #3455, #3462, #3464, #3472, #3478, #3479; several hundred generated programs moved from refused to accepted, none the other way.
- The owner decided #3298 (accept n², make it fast): budget 2²⁵ → 2²⁷ and two cuts (#3470), then −9% instructions and −18% memory (#3485). A 200-line chain is judged in about 0.55 s.
- Fixed a safe-build panic (#3454), the WorkerImportFinally Chrome flake (#3444, a driver wait), and a cost bound (#3436, #3422).
- Answered 13 of Jayson's dispatch questions and merged 12 of his green PRs.

**What I learned**

- Merging three green PRs that touch the same kernel rules back to back turned master red (#3486). Each was green alone. Merge such PRs one at a time with master CI between them; a clean `merge-tree` proves nothing about verdicts.
- The red was not a hole: #3479 had made the refused write safe, and the live twin needed a live write again. The sanitiser decides that question in minutes; ask it first.
- Constant cuts on the long chain give about 10% each. A large factor needs the shared history of kernel §8.1, which is a design change and needs a measured spike first.
- Two Chrome flakes in two days were both the driver reading the page before asynchronous work rendered. Look there first.
