## 2026-12-31 02:30 CET — a throws click-wait ends at the throw

**What I did.** Took the Chrome flake of `browser/inline/WorkerImportFinally` and its
ancestor `browser/managed/ImportFinally` (#3206, #2646): "the step was to make the page
throw, and it did not". I put a probe in a scratch copy of the page that logs the order of
the events on the main thread, and a driver copy that logs why the `click-wait` ended. In
150 Chrome runs the order was always the same: the probe's message (the stage text), then the
worker's `Defect` frame (the throw), then the native `ErrorEvent`. In 29 runs the wait ended
on the text, one task before the `Defect` frame; `settle()` does not wait for a native
worker, so in one of them the phase was read before the throw. The page and the runtime were
right: the page always threw. The driver's wait ended too early.

The fix is in `tests/browser/driver.mjs`: under `throws`, only the throw ends a `click-wait`.
The text is still checked, in the golden. Every other `throws click-wait` waits on the text
`"unreachable"`, which never shows, so they do not change. The new page
`browser/inline/WorkerLateDefect` holds the `Defect` frame back 200 ms and cancels the
worker's error event: with the old driver it fails 20 of 20 runs, with the new one it passes.
`click-wait` is now in the step lists of the driver and `tests/corpus/README.md`.

Measured in local headless Chrome, on a loaded machine: before, 4 failures in 300 runs of
`WorkerImportFinally [release]`, and 0 in 150 of `ImportFinally [release]`. After, 0 failures
in 200 + 100 runs of `WorkerImportFinally` (release, development) and 150 + 100 of
`ImportFinally`.

**What I learned.** A `click-wait` that may end on either of two events from a worker can
end between them: a timer task can run between two messages of the same port. When a step
checks one event, its wait must end at that event.
