## 2026-12-31 17:48 CET — the page driver counts Chrome's WebGPU promises

**What I did**

- Found why `browser/prerender/BaseGpu` sometimes showed "(the DOM did not change)" after
  `click #again` in Chrome (#3491). I logged, in the page, when `requestAdapter` was called, when
  it answered, and the DOM 100 ms after the snapshot. In every failure the answer came after the
  snapshot, and the DOM had changed 100 ms later. The page always rendered. The driver read too
  early.
- The cause: Chrome without `--webgpu` still has `navigator.gpu` (the page is a secure context),
  and `requestAdapter` answers null in real time, 0.3 to 4 ms later. The prelude counted WebGPU's
  promises only under `--webgpu`, so `settle` ended one turn after the click.
- The fix: the prelude counts them in every host that has them. The fake host replaces
  `navigator.gpu` and calls none of the counted methods, so `browser/gpu/` does not change.
- New page `browser/inline/GpuAdapterAsks`: 50 asks in a row. Old driver in Chrome: 50 failures
  in 50 runs. New: 0 in 50.

**What I learned**

- BaseGpu is the only page outside `browser/gpu/` that reaches the native WebGPU. Of the other
  host promises that `browser-base` waits on, Fullscreen and fetch are scripted and image decode is
  counted. One gap of the same kind is left, which no page reaches yet: a tracked `Http` request to
  a `data:` URL reads its body with `reader.read()`, which the driver does not count.
- The rate depends on load: 0 in 200 old runs on a machine at load 26, 14 in 200 with 40 more busy
  loops. A probe that wraps `requestAdapter` changes the timing too (14 in 200 at load 26).
