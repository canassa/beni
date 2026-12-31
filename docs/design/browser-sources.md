# Browser sources for WebGPU

This contract supplements WebGPU without importing all of HTML or WebCodecs.
All production implementation is beni over privileged Js operations.

**Handles are the generated native types** (aligned with option C,
2026-11-08; [workers.md](workers.md) §4). `Browser.Source.Input` is an
ordinary union over `Browser.Host.HTMLImageElement`, `ImageBitmap`,
`ImageData`, `HTMLVideoElement`, `VideoFrame`, `HTMLCanvasElement` and
`OffscreenCanvas`: every GPU copy source arm, none dropped. `Browser.Image`
names them `Element`, `Bitmap` and `Data`, `Browser.Video` `Element` and
`Frame`, and `Browser.Canvas` `Canvas`, `OffscreenCanvas` and, for
`ImageBitmapRenderingContext`, `BitmapRenderer` — type aliases, so the same
native identity flows between the modules and into GPU code with no
conversion. The shipped `Browser.Host` modules are the native-bindings
generator's output, byte for byte (`tests/native_bindings.zig`); they carry
no operation, so the realm check of a worker build covers these modules as
it covers any beni over `Js`: acquisition from an element names a Window-only
global and is refused in a worker entry (workers.md §4, *The worker global
allow-list*).

ImageData allocation accepts both rgba-unorm8 and rgba-float16 in either sRGB or
Display-P3. Wrapping a typed view retains the actual native typed view — a
`Binary.Uint8ClampedArray` for rgba-unorm8, a `Binary.Float16Array` for
rgba-float16, any other is `WrongPixelView` — and rejects shared, resizable,
detached or inconsistent pixel storage before construction. Allocation
RangeError is AllocationFailed. The HTML algorithms explicitly rethrow it.
Native origin-clean state remains host owned and cannot be guessed from URLs.

Image element decoding (`Image.decodeElement`; renamed 2026-11-08 so that it
does not clash with webgpu.md §3.2's `decode`, which `bitmap` and
`bitmapFromBytes` provide) waits in a cancellable fiber and classifies only
DOMException EncodingError. Bitmap creation preserves all options and the crop
overload, including negative crop widths/heights. Zero crops and zero resize
sizes are rejected before the host call. InvalidStateError is typed; any other
rejection enters Task.soon's defect path, including a late rejection after
cancellation. A bitmap produced after cancellation is closed immediately.
Closing a bitmap or frame affects all native aliases.

Encoded bytes (webgpu.md §3.2's `ImageInput`) decode with `bitmapFromBytes`:
the source's bytes are copied into a Blob of the given MIME type (so shared
storage is accepted) and handed to createImageBitmap, whose InvalidStateError
is then `DecodeFailed`.

VideoFrame construction takes any image source but ImageData (not a
CanvasImageSource). A timestamp is required except from a video element or a
frame. Every option is checked before the host call; the residual expected
failures are DOMException InvalidStateError (`InvalidSource`), SecurityError
(`Security`), and the TypeError a visible rectangle outside an image or video
element's private coded size raises (`InvalidRectangle`; amended 2026-11-08:
only for those two arms, whose coded size beni cannot read — every other
arm's rectangle is bounds-checked first, so a TypeError there is a defect).
The constructor checks the source before its rectangle, so `frame` does too:
a closed bitmap or frame is `Closed`, and a source with no pixels (a loading
or broken element, an empty canvas) is `InvalidSource`, before any rectangle
check.

### A frame from a pixel buffer

*Added 2026-12-30 (#2250).* `Video.frameFromBuffer source options` is the
constructor's second overload, `VideoFrame(data, VideoFrameBufferInit)`:

```text
Browser.Video.frameFromBuffer : Binary.Source, BufferOptions → Result BufferError Frame
Browser.Video.bufferOptions : PixelFormat, { width : Int, height : Int }, Int → BufferOptions
```

`BufferOptions` has every member of the pinned WebCodecs IDL (`@webref/idl`
3.86.0) but two: `format`, `codedSize` (codedWidth and codedHeight),
`timestamp`, `duration`, `layout`, `visibleRect`, `rotation`, `flip`,
`displaySize` (both sides or none) and `colorSpace`. `bufferOptions` takes the
three required ones and leaves the rest at the IDL's defaults. The two:

- `transfer` waits for #1299 with every other transfer. The pixels are copied.
- `metadata` is a dictionary to which the WebCodecs IDL gives no member, so a
  record for it would be empty. Its members (`captureTime`, `segments`,
  `backgroundBlur` and others) come from another specification, Media Capture
  Extensions, and wait for #3457. `frame` leaves it out too (the owner,
  2026-12-31).

`PixelFormat` is closed: the 23 values of VideoPixelFormat. The three colour
enumerations share value names, so their constructors begin with `Primaries`,
`Transfer` and `Matrix`; `TransferSrgb` is `iec61966-2-1`. A `Nothing` member of
`ColorSpace` is the IDL's null.

**Everything the algorithms refuse is refused in beni, before the host call**,
in this order. The checks read nothing of the host but the source's backing,
so they also come before the test for the constructor:

| Check | `BufferError` |
|---|---|
| the source's backing (`binary.md` §2) | `BufferBacking Binary.BackingError` |
| `timestamp` within ±(2^53 − 1), `duration` within 0 … 2^53 − 1 ([EnforceRange], narrower than `frame`'s) | `InvalidBufferTimestamp`, `InvalidBufferDuration` |
| each coded side is an integer in 1 … 2^32 − 1 | `InvalidCodedSize` |
| `rotation` is finite | `InvalidBufferRotation` |
| each display side is an integer in 1 … 2^32 − 1 | `InvalidDisplaySize` |
| Parse Visible Rect: finite, not negative, not empty, inside the coded size | `InvalidVisibleRect` |
| Verify Rect Offset Alignment: `x` and `y` are multiples of every plane's sub-sampling | `MisalignedVisibleRect horizontal vertical` (the multiples needed) |
| Compute Layout and Allocation Size: one layout per plane | `WrongPlaneCount expected given` |
| … an offset and a stride in 0 … 2^32 − 1 | `InvalidPlane plane` |
| … a stride holds a row of the plane | `StrideTooSmall plane least` |
| … a plane's size and its end are at most 2^32 − 1 | `PlaneTooLarge plane` |
| … no two planes overlap | `PlanesOverlap earlier plane` |
| the source holds the allocation size | `BufferTooSmall needed available` |
| the host has the constructor | `BufferUnsupported` |

Two readings of the algorithms:

- **The layout is computed over the coded size, not the visible rectangle.** The
  dated draft below passes parsedRect; the editor's draft corrects it to the
  coded size, and Chrome 153 does that (it refuses a stride that holds only the
  visible part of a row). A smaller answer would let a TypeError through.
- **A visible side under 1 is `InvalidVisibleRect`.** The algorithms truncate
  the sides after the check for 0, so 0.5 would give a frame with an empty
  visible rectangle; Chrome refuses it. A side of 2.5 is 2, in both.

After these checks one host failure is expected, a TypeError, with two causes.
A browser that does not know a format or a colour value throws it from the
enumeration's conversion (Chrome 153 has no `I420AP12`, `I422AP12` or
`I444AP12`, and knows every colour value), and a browser has limits of its own (Chrome 153 refuses a coded or a display side
above 32767). Only a TypeError is caught; 2 × 2 frames, which no limit refuses, are
then built and closed to tell the causes apart. When one of the same format
throws a TypeError, the answer is `FormatUnsupported format`; when one of the
same format and colour space does, `ColorSpaceUnsupported`; when neither does,
`HostLimit`. Every other exception is a defect and goes on. `HostLimit` is a
typed error, not a crash (the owner, 2026-12-31). It never hides a check of the
table: those run before the constructor, and only the constructor call is inside
the catch.

A host may round the coded size up and may move the visible rectangle, as the
specification allows: read the frame's `info`, not the options. Chrome 153 also
swaps `displaySize`'s two sides when the rotation is 90 or 270, where the
specification assigns them as given; beni passes them unchanged.

Canvas acquisition performs a native element type check. An HTML canvas
dimension reflects as `unsigned long`, whose setter resets a value above
2^31 − 1 to the default, so `create` and `resize` refuse it
(`InvalidDimension`). OffscreenCanvas dimensions are [EnforceRange] unsigned
long long, which throws a TypeError above 2^53 − 1, so `offscreen` and
`resizeOffscreen` refuse those first (amended 2026-11-08).
The offscreen readiness state is ContextValidationRequired; native consuming
operations test its private state.

Source readiness is a point-in-time observation, and cannot prove origin-clean
state or future validity. GPU operations repeat operation-specific checks and
classify host errors after state changes. An `<img>` with no source at all is
`Empty`; one whose source failed is `Broken`.

Bitmaprenderer acquisition and presentation retain native context identity.
Presenting consumes the bitmap. Offscreen snapshot uses the native
transferToImageBitmap operation; a canvas without a context is `NoContext`,
matched by DOMException InvalidStateError. `getContext("bitmaprenderer")` has
no expected exception until a canvas can be handed to another realm (#1299):
a canvas with another kind of context gives null, `ContextUnavailable`.

**Not offered yet: worker transfer** (#1299). Moving or copying a bitmap, a
frame, an OffscreenCanvas, ImageData or binary storage to or from a worker,
and `transferControlToOffscreen` (whose only use is to hand the canvas to
another realm), wait for the native transfer families and shared-name Wire
plans of #1299 (workers.md §5, §9). Until then no placeholder canvas exists,
so a canvas's width and height setters have no expected failure.

Primary algorithms (retrieved 2026-10-30):

- https://html.spec.whatwg.org/multipage/imagebitmap-and-animations.html
- https://html.spec.whatwg.org/multipage/embedded-content.html#dom-img-decode
- https://html.spec.whatwg.org/multipage/canvas.html#the-offscreencanvas-interface
- https://www.w3.org/TR/2026/WD-webcodecs-20261026/#videoframe
- https://webidl.spec.whatwg.org/#es-buffer-source-types
