## 2026-12-31 07:26 CET — Video frames: the owner's answers on HostLimit and metadata

**What I did**

Followed up #2250 (PR #3393) after the owner's two answers. `HostLimit` stays a typed error.
`browser/inline/VideoFrameBufferHost` has `#checks`: on a host that refuses the frame too, each
failing beni check gives its own `BufferError`. `metadata` stays out; the contract gives the
reason, and #3457 has the Media Capture fields.

**What I learned**

- `frameFromBuffer` made the init object inside the `TypeError` catch, so a `TypeError` of beni's own
  code would have been `HostLimit`. The object is now made before the catch.
- A check that fails on a host with no `VideoFrame` cannot show that `HostLimit` does not hide it.
  The host must refuse the frame too.
