## 2026-12-30 15:44 CET — a diagnostic session settles each call by its scopes

**What I did.** #2287: a WebGPU diagnostic session rejected everything it made when one scope
reported an error. `webgpu.md` §6.4 has a new part, *Settled by the scopes*, and `Gpu.Engine` keeps
a record per user scope: each forwarding call keeps the innermost scope of each filter, and a
report rejects only what was made under a scope that reported. A run that ends in `Err`, a loss or
a cancellation still rejects everything (§5). New page `browser/gpu/DiagnosticsSettled`;
`DiagnosticsForwarding` now opens its scope before its calls, because the late scope no longer
rejects them.

**What I learned.**

- A batch's callback is `sync`, but it can push a scope of the session in its middle. A snapshot at
  the end of the call would lose the scope from before the push, so the section collects both.
- One external texture can come from two batches of a session. It is accepted only when both
  batches are, so the engine writes the rejections after the acceptances.
- `test-webgpu` finds no adapter on this machine (#3396). With `VK_DRIVER_FILES` set to Chromium's
  `vk_swiftshader_icd.json`, 271 cases passed and `CancelledRequests` failed. That page also fails
  now and then with the old engine (#2956).
