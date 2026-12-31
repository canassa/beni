## 2026-12-31 00:17 CET — Listener removers are sync

**What I did**
- Reproduced #2519 on master `9ae365aba0`: a `Sub.on`, `Listen.each` or `Hosted.hook` start whose remover calls `Task.yieldNow` built with exit 0.
- Marked the returned remover `sync` in `Listen.each`, `Listen.open`, `Hosted.hook` and `Sub.on` (`platforms/browser-base/`), as #1649 did for `Task.callback`. The checker needed no change.
- Added `build/bad/inline/SubOnRemoverSuspends` and `build/bad/ListenRemoverSuspends`; amended `boundary.md` §9.8.5 and `browser-inline.md` §3.

**What I learned**
- A search of the `sync` signatures in `core/` and `platforms/` finds no other parameter whose result is an unmarked function the host calls.
- A new fixture on `browser` or `browser-tea` needs a line in `tests/corpus/browser/ported.txt` (#966). Write a new one for `browser-inline` when the platform does not matter.
- A topic file of the skill must stay under 300 lines; `effects.md` is at 299.
