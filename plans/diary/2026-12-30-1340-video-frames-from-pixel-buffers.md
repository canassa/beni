## 2026-12-30 13:40 CET — Video frames from pixel buffers

**What I did**

Added `Browser.Video.frameFromBuffer` (#2250): a VideoFrame from a `Binary.Source` and a typed
VideoFrameBufferInit, with the 23 pixel formats as a closed type. The contract is
`browser-sources.md`, *A frame from a pixel buffer*. beni does WebCodecs' checks before the host
call, so the gates run every refusal under happy-dom, which has no VideoFrame. Chrome's golden holds
the frames, their colour spaces and the pixels read back. `transfer` waits for #1299.

**What I learned**

- The dated WebCodecs draft computes the plane layout over the visible rectangle. The editor's draft
  corrects it to the coded size, and Chrome 153 does that.
- Chrome 153 has no `I420AP12`, `I422AP12` or `I444AP12`, and refuses a side above 32767. Both are
  a plain TypeError. A 2 × 2 frame of the same format tells them apart.
- Chrome 153 swaps the display width and height for a rotation of 90 or 270. The specification does
  not.
- A fixture that updates one options record many times is refused, correctly: each case makes its own.
