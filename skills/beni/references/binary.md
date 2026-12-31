# Binary storage and browser sources

`Binary` is in core. It works on every host that has the native type.

## Storage and views

- `Binary.Buffer` is the native `ArrayBuffer`. `Binary.SharedBuffer` is the native
  `SharedArrayBuffer`. Make them with `allocate` and `shared`. Both are fixed length.
- `Binary.View` has one constructor for each native view: `Int8Array`, `Uint8Array`,
  `Uint8ClampedArray`, `Int16Array`, `Uint16Array`, `Int32Array`, `Uint32Array`,
  `BigInt64Array`, `BigUint64Array`, `Float16Array`, `Float32Array`, `Float64Array`
  and `DataView`. Make a view with `view`, a `Backing` (`Local` or `Shared`), a
  `ViewKind` and a `ByteRange` (`{ byteOffset, byteLength }`, in bytes;
  `byteLength = Nothing` is the rest). `Binary.whole` is all of it. `dataView` makes
  a DataView over all of the storage. `kind` gives the kind of a view.
- `Binary.Source` is `WholeBuffer`, `WholeShared` or `ViewOf`. `sourceInfo` gives its
  byte offset, byte length, element length and if it is shared.
- All offsets, lengths and ranges in errors are bytes.
- A scalar read or write offset is in bytes, from the start of the view. Give
  `Binary.Little` or `Binary.Big` for a value wider than one byte.
- Each function has its own error type with only the failures it can have:
  `AllocationError`, `SharedError`, `ViewError`, `AccessError`, `WriteError`,
  `Float16Error`, `CopyError`, `ListError`, `TransferError`, `WordError`.
- Each operation checks the storage first. Detached storage is `Detached`.
  Resizable or growable storage is `ResizableBacking`, also when it is in bounds
  (`BackingError`, inside the other error types).
- Shared storage is found in every realm, also storage from another realm. On a
  host with the ES2024 `detached` and `growable` properties, this check reads two
  properties and throws nothing.
- `transfer` moves the storage to a new buffer in the same realm. After it, the old
  buffer and all its views are detached. Moving storage to a worker is not available.

```beni platform=node
import Binary
import Node exposing (Program)


main : Program
main =
    case ( Binary.allocate 8, Binary.word64 4294967295 1 ) of
        ( Ok buffer, Ok exact ) →
            Node.print (Debug.toString (bytes buffer exact))
        _ →
            Node.print "setup failed"


bytes : Binary.Buffer, Binary.Word64 → Result Binary.AccessError (List Int)
bytes buffer exact =
    view = Result.mapError (Binary.dataView (Binary.Local buffer)) Binary.AccessBacking?
    Binary.writeWord64 view 0 Binary.Little exact?
    Result.mapError (Binary.toList (Binary.ViewOf view)) Binary.AccessBacking
```

## Regions

`Binary.Region` makes a view that is checked once. Use a region in a loop that
reads or writes many values.

- `Region.region view` checks the storage. Detached storage is `Detached`.
  Resizable or growable storage is `ResizableBacking`.
- After that, a read or a write checks only the bounds and the value. The read
  and write functions have the same names as in `Binary` (`readU8`, `writeF32`,
  `readWord64`, …). Offsets are bytes from the start of the view. Give the
  `Endian` for a value wider than one byte.
- A region whose storage is detached later gives `Err Detached`. It never gives
  a wrong value.
- `Region.readOnly` makes a `Region ReadOnly`. It has no write functions. A write
  to it is a type error.
- `Region.view`, `Region.byteLength` and `Region.sourceInfo` read the region.
- `Gpu.MappedRange.region` and `readRegion` make a region of mapped GPU memory.
  `region` of a read mapping is `ReadOnlyMapping`.
- The errors are `Region.AccessError`, `Region.WriteError` and
  `Region.Float16Error`. They do not have `ResizableBacking`.

```beni platform=node
import Binary
import Binary.Region as Region exposing (ReadWrite, Region)
import Node exposing (Program)


main : Program
main =
    case Binary.allocate 16 of
        Ok buffer →
            Node.print (Debug.toString (sum buffer))
        Err _ →
            Node.print "no storage"


sum : Binary.Buffer → Result String Float
sum buffer =
    view = Result.mapError (Binary.dataView (Binary.Local buffer)) Debug.toString?
    region = Result.mapError (Region.region view) Debug.toString?
    fill region 0?
    Result.mapError (total region 0 0) Debug.toString


fill : Region ReadWrite, Int → Result String ⊤
fill region index =
    if index == 4 then
        Ok ⊤
    else
        Result.mapError
            (Region.writeF32 region (index * 4) Binary.Little (toFloat index))
            Debug.toString?
        fill region (index + 1)


total : Region ReadWrite, Int, Float → Result Region.AccessError Float
total region index acc =
    if index == 4 then
        Ok acc
    else
        value = Region.readF32 region (index * 4) Binary.Little?
        total region (index + 1) (acc + value)
```

## Bulk operations

`Binary` and `Binary.Region` have the same bulk functions. Each call checks the
storage, the whole range and every value one time. Then it runs at host speed. A
call that fails writes nothing.

- `fill view range byte` sets all the bytes of a `ByteRange` to one byte value.
- `copyWithin view to range` copies a byte range to another offset of the same view.
  The ranges can overlap.
- `writeU8s`, `writeI8s`, `writeU16s`, `writeI16s`, `writeU32s`, `writeI32s`,
  `writeF16s`, `writeF32s`, `writeF64s` and `writeWord64s` write a `List` from a byte
  offset. An integer out of range is `InvalidValueAt index value minimum maximum`.
- `readU8s` to `readF64s` and `readWord64s` read a count of values from a byte offset
  into a `List`.
- Give the `Endian` for values wider than one byte. Offsets and errors are bytes.

## Exact 64-bit words

`Word64` keeps two exact unsigned 32-bit words. `word64ToInt` and
`word64ToSignedInt` give `Err PrecisionLost` when the `Int` cannot hold the exact
value. Do not write a large decimal `Int` and expect the lost bits to come back.
`readWord64` and `writeWord64` read and write all 64 bits.

## Atomics

`Binary.Atomics.access` runs a native atomic operation on an integer view at an
element index. `BigInt64Array` and `BigUint64Array` take and give `Words`. The other
integer views take and give `Number`; a `Number` outside the view's element range
(for example 300 on a `Uint8Array`) is `Err InvalidValue`. Other views are
`Err InvalidView`. Ordinary
scalar reads and writes are not atomic.

## WGSL layout

`Binary.Wgsl` describes a host-shareable WGSL layout: scalars, vectors, column-major
matrices, fixed and runtime arrays, and structures with explicit `align` and `size`.
Read `members`, `stride` and `byteSize`; do not guess the padding of a `vec3`.
`uniform` checks the standard or the legacy uniform rules. It does not change the
shader. `encode` and `decode` use little-endian bytes and write zero into padding.

## Send bytes

On the browser platforms, `Http.bytesBody mime buffer` is a request body of bytes.
`Http.bytesPart name mime buffer` is a part of bytes in `Http.multipartBody`, beside
`Http.stringPart name value`. The server sees the filename `blob` for the part.

- Both copy the bytes when you call them. A later write to the buffer, or its
  `transfer`, changes nothing that is sent. You keep the buffer.
- A buffer that cannot be copied is `Err (BadRequest (UnreadableBytes error))`, with a
  `Binary.CopyError`. Nothing is sent.
- A MIME type that the host cannot send is `Err (BadRequest (InvalidHeader "Content-Type"))`.
  A `Content-Type` header replaces the MIME type of a `bytesBody`.

```beni platform=browser-tea
import Binary
import Cmd exposing (Cmd)
import Http


pub upload : String, Binary.Buffer, (Result Http.Error String → msg) → Cmd msg
upload title png toMsg =
    Http.send
        { method = "POST"
        , headers = []
        , url = "/api/photos"
        , body =
            Http.multipartBody
                [ Http.stringPart "title" title, Http.bytesPart "photo" "image/png" png ]
        , expect = Http.expectString
        , timeout = Nothing
        , tracker = Nothing
        }
        toMsg
```

## Browser sources

The browser platforms export `Browser.Image`, `Browser.Video`, `Browser.Canvas` and
`Browser.Source`. Their handles are the native browser objects.

- `Browser.Image`: `Element`, `Bitmap` and `Data` (ImageData). `byId`, `load`,
  `decodeElement`, `data`, `dataFromView`, `pixels`, `bitmap`, `bitmapFromBytes`, `close`.
- `Browser.Video`: `Element` and `Frame` (VideoFrame). `byId`, `frame`,
  `frameFromBuffer`, `clone`, `close`, `closed`, `info`.
- `Browser.Canvas`: `Canvas`, `OffscreenCanvas` and `BitmapRenderer`. `byId`,
  `create`, `offscreen`, `resize`, `resizeOffscreen`, `bitmapRenderer`, `present`,
  `snapshot`. A canvas
  dimension above 2^31 − 1 (an offscreen one above 2^53 − 1) is `InvalidDimension`.
- `Browser.Source.Input` has all seven GPU image sources. `Source.info` reads the
  size and the state now; it does not prove that the source stays valid.

`load`, `decodeElement`, `bitmap` and `bitmapFromBytes` wait in a fiber. `bitmapFromBytes` decodes
encoded image bytes (give the MIME type, for example `image/png`). Closing a bitmap or a frame closes it
for all its aliases. `present` uses the bitmap: after it, the bitmap is closed.

### A video frame from bytes

`Video.frameFromBuffer source options` copies the pixels of a `Binary.Source` into a new
`Frame`. `Video.bufferOptions format size timestamp` makes the options; the timestamp is in
microseconds. Call it for each frame, and change the other fields with a record update:

```text
options = Video.bufferOptions Video.NV12 { width = 640, height = 480 } 0
Video.frameFromBuffer (Binary.WholeBuffer pixels) { options | rotation = 90 }
```

- `format` is one of the 23 WebCodecs pixel formats (`I420`, `NV12`, `RGBA`, …).
- With `layout = Nothing` the planes are tightly packed. With `Just`, give one
  `{ offset, stride }` in bytes for each plane.
- The source must hold all of `codedSize`, also when `visibleRect` shows a part of it.
- For a format with sub-sampled planes, `x` and `y` of `visibleRect` must be multiples of
  the numbers in `MisalignedVisibleRect`.
- `FormatUnsupported` and `ColorSpaceUnsupported` are values that this browser does not
  know. `HostLimit` is a size that only this browser refuses. Handle the three; they are
  not defects of the program.
- The browser can round the coded size up. Read `Video.info frame`.
- Close each frame after use with `Video.close`.

## Errors

Each failure that the host documents for an operation is one typed error. An
unexpected host failure stops the program; do not catch it. `Binary.shared` gives
`Err IsolationRequired` in a page that is not cross-origin isolated.

Sources: `docs/design/binary.md` §1–§8; `docs/design/boundary.md` §9.8.12; `docs/design/browser-sources.md`;
`docs/design/webgpu.md` §3.1, §3.2; `core/Binary.beni`; `core/Binary/Atomics.beni`;
`core/Binary/Wgsl.beni`; `core/Binary/Region.beni`;
`platforms/browser-base/Browser/Image.beni`, `Video.beni`, `Canvas.beni`, `Source.beni`.
