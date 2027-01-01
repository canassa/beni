## 2026-12-31 09:26 CET — A program that a platform makes is refused in `main`

**What I did.** A review question on #3426 (when has the path no call of the program?) showed one more
case of #2448. When a platform's module makes the program (`Browser.prerender (Ready.program ⊤)`),
the purity walk starts in that module, and `prerender_impure` was still reported in the platform's
file. It now points at the program that `main` prerenders, and the last sentence names the
declaration that holds the effect (`prerender.md` §3.1).

**What I learned.** The program's record is not always in the program's own module. A walk that starts
at the record must not take its first module for the app's.
