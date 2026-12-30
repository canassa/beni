## 2026-12-30 20:40 CET — a control page for the WebGPU harness

**What I did**

- Answered the review of #3414. `DifferentialControl` gives the harness's two
  halves sequences that differ in one number, so the gates show that a
  difference is reported. It also pins the words of the three shaders against
  answers worked out by hand, on the fake host and in Chrome.
- Removed a second copy of webgpu.md's sections 4 to 10 that my edit had made.

**What I learned**

- I cut the document at a marker text that also occurs earlier in the file, and
  pushed without reading the diff. Search a marker from the place of the edit,
  and read `git diff --stat` of a document before the push: 1228 added lines
  for one paragraph is visible at once.
