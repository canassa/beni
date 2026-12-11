## 2026-12-11 09:38 CET — License the repository: MIT, and the runtime MIT-0

**What I did.** Added `LICENSE` (MIT) at the root and `LICENSE-RUNTIME` (MIT-0) for `core/` and `platforms/`, and a License section in the README. The owner chose both on 2026-12-11.

**What I learned.** The runtime that beni emits into every program is the part whose license reaches users: under MIT, a strict reading makes every bundle carry the notice. MIT-0 removes that while the compiler stays MIT. No file under `core/` or `platforms/` carries third-party code; the vendored test files and the examples keep their own licenses.
