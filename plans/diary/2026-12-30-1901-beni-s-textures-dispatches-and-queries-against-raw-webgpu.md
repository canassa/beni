## 2026-12-30 19:01 CET — beni's textures, dispatches and queries against raw WebGPU

**What I did**

- The differential harness (`GpuDiff`, webgpu.md §10) drew buffer operations
  only. It now has four families, a page each: buffers, textures, compute
  dispatches and query sets (#2305).
- The generator tracks what each slot holds. It builds an operation that is
  valid on its edges and spoils one parameter in one operation of four.
- The fake host keeps texels, checks texel copies, views, bind groups, usage
  scopes, dispatches and query sets from the pinned specification, and runs the
  harness's three shaders as JavaScript functions.
- Each page ends a step with a count of how often each operation was accepted,
  and a difference names the first operation answered differently.
- Three wrappers broken on purpose were each caught, with seed and sequence.
- Chrome's WebGPU gives the same goldens as the fake. One sweep of the seeds 17
  to 64 of each family, on both hosts, found no difference.

**What I learned**

- Independent random parameters almost never make a valid copy: 38 of 39 buffer
  copies of the old generator were refused, and every seed still said "agree".
  Count what a random test accepts before you trust it.
- The page driver gives a click 10 s. Forty-eight seeds of compute in one click
  pass that limit on SwiftShader, and it looks like a hang.
- The sibling scan refuses `const { a = 0, b } = x` (#3410).
- Not done: render pipelines and draws, bundles, error-scope sessions, batches
  and a family that mixes all of them.
