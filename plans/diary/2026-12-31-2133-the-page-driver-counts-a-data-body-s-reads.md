## 2026-12-31 21:33 CET — the page driver counts a data: body's reads

**What I did.** #3503: the page driver's prelude counted a `data:` fetch and its `Response` body
methods, but a tracked `Http` request reads its body with the reader of `response.body`, chunk by
chunk (`platforms/browser-base/Http.beni`, `chunks`). For a `data:` URL each `read()` is a native
promise of the host, answered in real time, so `settle` did not wait for it. Now the prelude wraps
the answer's `body.getReader`, and counts each `read()` of the reader it returns, as it counts the
body methods. Page `browser/inline/HttpTrackedDataReads`: a click makes 50 tracked `data:`
requests in a row. In headless Chrome with the `test-browser` flags it failed 50 of 50 runs with
the old driver ("the DOM did not change"), development and release builds, and passed 50 of 50
with the new one. Under happy-dom it passes with both drivers.

**What I learned.** The failure is certain, not flaky, with 50 reads in a row: the first read that
the host answers after the settle's turn ends the wait. The same shape as #3491's WebGPU asks, and
the same fix: count the host promise from its call to its answer, no sleep.
