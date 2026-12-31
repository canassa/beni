## 2026-12-31 07:21 CET — An unmount cancels a waiting GPU frame

**What I did**

- Added the page `tests/corpus/browser/gpu/FrameUnmounted` (#2268). A command fiber draws a WebGPU
  frame and sends the outcome to `update`. A second frame waits for held scope pops;
  `stop` unmounts the page, and the bracket around that frame is released with `Cancelled`. The
  release lets the pops settle, and still no outcome reaches `update`.
- The issue asked for a `Browser.hosted` page. The answer to my question was: use `Tea.element` on
  `browser-inline`, because `Browser.hosted` retires with #966. `webgpu.md` §8 now says so.
- Opened #3396: `test-webgpu` finds no adapter on a host whose Vulkan loader does not find Chromium's
  SwiftShader driver.

**What I learned**

- `tests/platforms/gpu` is over `browser-inline` since #2795, which has no `Browser.hosted`. The old
  `browser` platform has it, but exports no `stop`, so a page there cannot show an unmount.
- `GpuHost.inject "pops-held"` keeps a fiber parked in `Frame.submit` for as long as a test needs.
- With `VK_DRIVER_FILES` set to Chromium's `vk_swiftshader_icd.json`, `test-webgpu` finds its adapter.
