// The WebGPU fixtures' host (docs/design/webgpu.md §10). `inject` prepares
// it once per page: under `zorg build test-webgpu` the driver sets
// `__beniWebGpuNative` and the host is Chrome's own WebGPU; anywhere else
// it is the fake below, which keeps to the IDL's shapes and resolves every
// promise on a microtask, so the gates' happy-dom can run the engine's
// wrapper logic. A fault then wraps the native method it is about, on
// whichever host is there.
//
// The fake is not WebGPU: it validates nothing a fixture does not ask it to.
// Where it differs from Chrome's, on purpose:
// - every promise settles on a microtask, never after GPU work:
//   `onSubmittedWorkDone` resolves at once, a map one microtask after it is
//   asked for (or, under "maps-held", when `releaseMaps` says);
// - a device's loss changes no outcome of its own: a pending map is not
//   rejected by a loss, and work submitted on a lost device still "runs";
// - it runs no shader, so a dispatch writes nothing and a draw colours
//   nothing (those pages have a `.webgpu-expected` for Chrome's answer);
//   writes and copies of a plain color format move real texels;
// - its validation is the rules the fixtures and the differential
//   harness reach (buffers, textures, views, copies, samplers), as the
//   pinned specification states them, and its error messages are its own;
// - its error classes (`GPUValidationError` and the rest) are plain
//   functions installed on the page, and `SharedArrayBuffer` exists where
//   a Chrome page without cross-origin isolation has none.

// Where it departs from the specification on purpose:
// - a render or an external image writes no texel, and a compressed or
//   depth-or-stencil texture keeps none, so such a pixel fixture compares
//   in `test-webgpu` only (`.webgpu-expected`);
// - no shader runs, and a pipeline is valid when its entry points exist;
// - a canvas presents its current texture on the next task (`setTimeout`),
//   not at the browser's rendering update, and a presented texture is
//   treated as destroyed by later encodings;
// - every promise settles on a microtask, so frames and batches run in one
//   task unless a fixture waits on a timer;
// - only the validation rules a fixture reaches are modelled.

const native = () => globalThis.__beniWebGpuNative === true;

// ---- The fake host --------------------------------------------------------

const limitDefaults = {
  maxTextureDimension1D: 8192, maxTextureDimension2D: 8192, maxTextureDimension3D: 2048,
  maxTextureArrayLayers: 256, maxBindGroups: 4, maxBindGroupsPlusVertexBuffers: 24,
  maxImmediateSize: 64, maxBindingsPerBindGroup: 1000,
  maxDynamicUniformBuffersPerPipelineLayout: 8, maxDynamicStorageBuffersPerPipelineLayout: 4,
  maxSampledTexturesPerShaderStage: 16, maxSamplersPerShaderStage: 16,
  maxStorageBuffersPerShaderStage: 8, maxStorageBuffersInVertexStage: 8,
  maxStorageBuffersInFragmentStage: 8, maxStorageTexturesPerShaderStage: 4,
  maxStorageTexturesInVertexStage: 4, maxStorageTexturesInFragmentStage: 4,
  maxUniformBuffersPerShaderStage: 12, maxUniformBufferBindingSize: 65536,
  maxStorageBufferBindingSize: 134217728, minUniformBufferOffsetAlignment: 256,
  minStorageBufferOffsetAlignment: 256, maxVertexBuffers: 8, maxBufferSize: 268435456,
  maxVertexAttributes: 16, maxVertexBufferArrayStride: 2048, maxInterStageShaderVariables: 16,
  maxColorAttachments: 8, maxColorAttachmentBytesPerSample: 32,
  maxComputeWorkgroupStorageSize: 16384, maxComputeInvocationsPerWorkgroup: 256,
  maxComputeWorkgroupSizeX: 256, maxComputeWorkgroupSizeY: 256, maxComputeWorkgroupSizeZ: 64,
  maxComputeWorkgroupsPerDimension: 65535,
};

// Features of the fake adapter: names of the pin, and one it does not list.
const adapterFeatures = ["depth-clip-control", "timestamp-query", "x-beni-unlisted"];

const lostInfo = (reason, message) => ({ reason, message });

// GPUTextureUsage bits the fake checks.
const TEXTURE_COPY_SRC = 1;
const TEXTURE_COPY_DST = 2;
const TEXTURE_STORAGE_BINDING = 8;
const TEXTURE_RENDER_ATTACHMENT = 16;
const TEXTURE_TRANSIENT_ATTACHMENT = 32;
// GPUBufferUsage and GPUMapMode bits the fake checks.
const MAP_READ = 1;
const MAP_WRITE = 2;
const COPY_SRC = 4;
const COPY_DST = 8;
const operationError = (message) => new globalThis.DOMException(message, "OperationError");
const abortError = (message) => new globalThis.DOMException(message, "AbortError");
// Every fake buffer: its storage and map state.
const fakeBuffers = new globalThis.WeakMap();
// Every fake shader module's source, and every command buffer's commands.
const fakeModules = new globalThis.WeakMap();
const fakeCommands = new globalThis.WeakMap();

// ---- Textures (the specification's §6 and its *Copies*) -------------------
//
// Every fake texture's state, and every fake view's: never on the object
// the page holds, as a buffer's is.
const fakeTextures = new globalThis.WeakMap();
const fakeViews = new globalThis.WeakMap();
// The plain color formats of *Texture Format Capabilities*, each with the
// bytes of one texel: the only formats the fake keeps texels of. A
// compressed or depth-or-stencil texture has its range checks and no texels.
const texelBytes = {
  r8unorm: 1, r8snorm: 1, r8uint: 1, r8sint: 1, rg8unorm: 2, rg8snorm: 2, rg8uint: 2, rg8sint: 2,
  rgba8unorm: 4, "rgba8unorm-srgb": 4, rgba8snorm: 4, rgba8uint: 4, rgba8sint: 4, bgra8unorm: 4, "bgra8unorm-srgb": 4,
  r16unorm: 2, r16snorm: 2, r16uint: 2, r16sint: 2, r16float: 2,
  rg16unorm: 4, rg16snorm: 4, rg16uint: 4, rg16sint: 4, rg16float: 4,
  rgba16unorm: 8, rgba16snorm: 8, rgba16uint: 8, rgba16sint: 8, rgba16float: 8,
  r32uint: 4, r32sint: 4, r32float: 4, rg32uint: 8, rg32sint: 8, rg32float: 8, rgba32uint: 16, rgba32sint: 16, rgba32float: 16,
  rgb10a2uint: 4, rgb10a2unorm: 4, rg11b10ufloat: 4, rgb9e5ufloat: 4,
};
const depthFormats = ["stencil8", "depth16unorm", "depth24plus", "depth24plus-stencil8", "depth32float", "depth32float-stencil8"];
// The plain color formats a device with no optional feature cannot render
// to, and those it can bind as storage textures.
const unrenderable = ["r8snorm", "rg8snorm", "rgba8snorm", "rg11b10ufloat", "rgb9e5ufloat"];
const storable = ["rgba8unorm", "rgba8snorm", "rgba8uint", "rgba8sint", "rgba16uint", "rgba16sint", "rgba16float", "r32uint", "r32sint", "r32float", "rg32uint", "rg32sint", "rg32float", "rgba32uint", "rgba32sint", "rgba32float", "r16unorm", "r16snorm", "rg16unorm", "rg16snorm", "rgba16unorm", "rgba16snorm"];
// The width and height of a format's texel block.
const blockOf = (format) => {
  if (texelBytes[format] !== undefined || depthFormats.includes(format)) return [1, 1];
  const astc = /^astc-(\d+)x(\d+)/.exec(format);
  return astc === null ? [4, 4] : [globalThis.Number(astc[1]), globalThis.Number(astc[2])];
};
const renderable = (format) => depthFormats.includes(format) || (texelBytes[format] !== undefined && !unrenderable.includes(format));
const plainFormat = (format) => format.replace("-srgb", "");
// The two forms of a GPUExtent3D and of a GPUOrigin3D.
const extentOf = (size) => ({ width: size.width ?? size[0], height: size.height ?? size[1] ?? 1, depth: size.depthOrArrayLayers ?? size[2] ?? 1 });
const originOf = (origin = {}) => ({ x: origin.x ?? origin[0] ?? 0, y: origin.y ?? origin[1] ?? 0, z: origin.z ?? origin[2] ?? 0 });
// "maximum mipLevel count".
const maxMips = (dimension, size) => (dimension === "1d" ? 1 : globalThis.Math.floor(globalThis.Math.log2(globalThis.Math.max(size.width, size.height, dimension === "3d" ? size.depth : 1))) + 1);
// "validating GPUTextureDescriptor", without its feature-gated rules.
const textureValid = (s) => {
  const { size, dimension, format, usage, mips, samples } = s;
  if (usage === 0 || (usage & ~63) !== 0) return false;
  if (size.width === 0 || size.height === 0 || size.depth === 0 || mips === 0) return false;
  if (samples !== 1 && samples !== 4) return false;
  const compressed = texelBytes[format] === undefined && !depthFormats.includes(format);
  const depth = depthFormats.includes(format);
  if (dimension === "1d" && (size.width > limitDefaults.maxTextureDimension1D || size.height !== 1 || size.depth !== 1 || samples !== 1 || compressed || depth)) return false;
  if (dimension === "2d" && (size.width > limitDefaults.maxTextureDimension2D || size.height > limitDefaults.maxTextureDimension2D || size.depth > limitDefaults.maxTextureArrayLayers)) return false;
  if (dimension === "3d" && (globalThis.Math.max(size.width, size.height, size.depth) > limitDefaults.maxTextureDimension3D || samples !== 1 || compressed || depth)) return false;
  const [blockWidth, blockHeight] = blockOf(format);
  if (size.width % blockWidth !== 0 || size.height % blockHeight !== 0) return false;
  if (samples > 1 && (mips !== 1 || size.depth !== 1 || (usage & TEXTURE_STORAGE_BINDING) !== 0 || (usage & TEXTURE_RENDER_ATTACHMENT) === 0 || !renderable(format))) return false;
  if (mips > maxMips(dimension, size)) return false;
  if ((usage & TEXTURE_RENDER_ATTACHMENT) !== 0 && (!renderable(format) || dimension === "1d")) return false;
  if ((usage & TEXTURE_STORAGE_BINDING) !== 0 && !storable.includes(format)) return false;
  if ((usage & TEXTURE_TRANSIENT_ATTACHMENT) !== 0 && (usage !== (TEXTURE_TRANSIENT_ATTACHMENT | TEXTURE_RENDER_ATTACHMENT) || s.viewFormats.length !== 0 || dimension !== "2d" || mips !== 1 || size.depth !== 1)) return false;
  return s.viewFormats.every((f) => plainFormat(f) === plainFormat(format));
};
// The size of a mip level: a 3d texture's depth halves, an array's layers
// do not.
const mipExtent = (s, mip) => {
  const half = (n) => globalThis.Math.max(1, n >> mip);
  return { width: half(s.size.width), height: half(s.size.height), depth: s.dimension === "3d" ? half(s.size.depth) : s.size.depth };
};
// The texels of a mip level, zero until written, as the specification
// initialises them.
const mipTexels = (s, mip) => {
  let texels = s.levels.get(mip);
  if (texels === undefined) {
    const { width, height, depth } = mipExtent(s, mip);
    texels = new globalThis.Uint8Array(width * height * depth * texelBytes[s.format]);
    s.levels.set(mip, texels);
  }
  return texels;
};
// One side of a texel copy: the texture's state, its mip level and origin.
// Its aspect is checked in a copy between textures only.
const copySide = (info) => ({ s: fakeTextures.get(info.texture), mip: info.mipLevel ?? 0, origin: originOf(info.origin), aspect: info.aspect ?? "all" });
// "validating GPUTexelCopyTextureInfo", with its copy range.
const sideValid = ({ s, mip, origin }, size) => {
  if (!s.valid || mip >= s.mips) return false;
  const [blockWidth, blockHeight] = blockOf(s.format);
  const level = mipExtent(s, mip);
  const width = globalThis.Math.ceil(level.width / blockWidth) * blockWidth;
  const height = globalThis.Math.ceil(level.height / blockHeight) * blockHeight;
  if (origin.x + size.width > width || origin.y + size.height > height || origin.z + size.depth > level.depth) return false;
  if ([origin.x, size.width].some((n) => n % blockWidth !== 0) || [origin.y, size.height].some((n) => n % blockHeight !== 0)) return false;
  const whole = size.width === width && size.height === height && size.depth === level.depth;
  return whole || (!depthFormats.includes(s.format) && s.samples === 1);
};
// "validating texture buffer copy" of a plain color format; the layout of
// any other is not checked.
const layoutValid = (side, layout, byteSize, size, usage, aligned) => {
  if (!sideValid(side, size) || side.s.samples !== 1 || (side.s.usage & usage) === 0) return false;
  const bytes = texelBytes[side.s.format];
  if (bytes === undefined) return true;
  const offset = layout.offset ?? 0;
  const bytesPerRow = layout.bytesPerRow;
  const rowsPerImage = layout.rowsPerImage;
  if (aligned && offset % bytes !== 0) return false;
  const lastRow = size.width * bytes;
  if ((size.height > 1 || size.depth > 1) && bytesPerRow === undefined) return false;
  if (size.depth > 1 && rowsPerImage === undefined) return false;
  if (bytesPerRow !== undefined && bytesPerRow < lastRow) return false;
  if (rowsPerImage !== undefined && rowsPerImage < size.height) return false;
  let required = 0;
  if (size.depth > 0) {
    required += (bytesPerRow ?? 0) * (rowsPerImage ?? 0) * (size.depth - 1);
    if (size.height > 0) required += (bytesPerRow ?? 0) * (size.height - 1) + lastRow;
  }
  return offset + required <= byteSize;
};
// Call `each(at, texel, length)` for every row of the copy: its offset in
// the linear data, its offset in the mip level's texels, its length.
const eachRow = ({ s, mip, origin }, layout, size, each) => {
  const bytes = texelBytes[s.format];
  const level = mipExtent(s, mip);
  for (let z = 0; z < size.depth; z += 1)
    for (let y = 0; y < size.height; y += 1) {
      const at = (layout.offset ?? 0) + (z * (layout.rowsPerImage ?? 0) + y) * (layout.bytesPerRow ?? 0);
      const texel = (((origin.z + z) * level.height + origin.y + y) * level.width + origin.x) * bytes;
      each(at, texel, size.width * bytes);
    }
};
const linearToTexture = (data, side, layout, size) => {
  if (texelBytes[side.s.format] === undefined) return;
  const texels = mipTexels(side.s, side.mip);
  eachRow(side, layout, size, (at, texel, length) => texels.set(data.subarray(at, at + length), texel));
};
const textureToLinear = (side, data, layout, size) => {
  if (texelBytes[side.s.format] === undefined) return;
  const texels = mipTexels(side.s, side.mip);
  eachRow(side, layout, size, (at, texel, length) => data.set(texels.subarray(texel, texel + length), at));
};
// Whether two sides of a copy name a subresource in common: the same mip
// level and, but for a 3d texture, a common layer.
const sidesOverlap = (a, b, size) => a.s === b.s && a.mip === b.mip && (a.s.dimension !== "2d" || (a.origin.z < b.origin.z + size.depth && b.origin.z < a.origin.z + size.depth));
// "resolving GPUTextureViewDescriptor defaults", then createView's rules
// but those of a single aspect and of a swizzle.
const resolveView = (s, d) => {
  const arrayLayers = s.dimension === "2d" ? s.size.depth : 1;
  const dimension = d.dimension ?? (s.dimension !== "2d" ? s.dimension : arrayLayers === 1 ? "2d" : "2d-array");
  const baseMip = d.baseMipLevel ?? 0;
  const baseLayer = d.baseArrayLayer ?? 0;
  const layers = d.arrayLayerCount ?? (dimension === "cube" ? 6 : dimension === "2d-array" || dimension === "cube-array" ? arrayLayers - baseLayer : 1);
  const v = { s, dimension, baseMip, mips: d.mipLevelCount ?? s.mips - baseMip, baseLayer, layers, format: d.format ?? s.format, usage: (d.usage ?? 0) === 0 ? s.usage : d.usage, valid: false };
  const square = s.size.width === s.size.height;
  const shapes = {
    "1d": s.dimension === "1d" && layers === 1,
    "2d": s.dimension === "2d" && layers === 1,
    "2d-array": s.dimension === "2d",
    cube: s.dimension === "2d" && layers === 6 && square,
    "cube-array": s.dimension === "2d" && layers % 6 === 0 && square,
    "3d": s.dimension === "3d" && layers === 1,
  };
  v.valid =
    s.valid &&
    ((d.aspect ?? "all") !== "all" || v.format === s.format || s.viewFormats.includes(v.format)) &&
    (v.usage & ~s.usage) === 0 &&
    ((v.usage & TEXTURE_RENDER_ATTACHMENT) === 0 || renderable(v.format)) &&
    ((v.usage & TEXTURE_STORAGE_BINDING) === 0 || storable.includes(v.format)) &&
    v.mips > 0 &&
    baseMip + v.mips <= s.mips &&
    layers > 0 &&
    baseLayer + layers <= arrayLayers &&
    (s.samples === 1 || dimension === "2d") &&
    shapes[dimension];
  return v;
};

// Every render command the page issued, as text, for a fixture to read with
// `GpuHost.commands`: a handle shows its label, a list its length.
// ---- Kernels ----------------------------------------------------------------
//
// The compute shaders the differential harness runs, each with what it
// binds in group 0 and, for the fake, the same function in JavaScript over
// the bound words: `run(bound, invocations)`. The fake knows a kernel by its
// source. It checks the bindings and dispatches of these only; of any
// other shader it sees no more than its entry points, and runs nothing.
// A change to a source needs the same change to its function: the page
// `DifferentialControl` pins the words each one writes, on both hosts.
const kernelHead = `@compute @workgroup_size(4)
fn main(@builtin(global_invocation_id) id : vec3u, @builtin(num_workgroups) groups : vec3u) {
  let i = id.x + 4u * groups.x * (id.y + groups.y * id.z);`;
const kernels = {
  affine: {
    wgsl: `@group(0) @binding(0) var<storage, read> a : array<u32>;
@group(0) @binding(1) var<storage, read_write> b : array<u32>;
${kernelHead}
  if (i < min(arrayLength(&a), arrayLength(&b))) { b[i] = a[i] * 3u + i; }
}`,
    bindings: [{ type: "read-only-storage", min: 4 }, { type: "storage", min: 4 }],
    run: ([a, b], invocations) => {
      for (let i = 0; i < globalThis.Math.min(invocations, a.length, b.length); i += 1) b[i] = globalThis.Math.imul(a[i], 3) + i;
    },
  },
  scale: {
    wgsl: `struct Line { slope : u32, start : u32 }
@group(0) @binding(0) var<uniform> a : Line;
@group(0) @binding(1) var<storage, read_write> b : array<u32>;
${kernelHead}
  if (i < arrayLength(&b)) { b[i] = b[i] * a.slope + a.start; }
}`,
    bindings: [{ type: "uniform", min: 8 }, { type: "storage", min: 4 }],
    run: ([a, b], invocations) => {
      for (let i = 0; i < globalThis.Math.min(invocations, b.length); i += 1) b[i] = globalThis.Math.imul(b[i], a[0]) + a[1];
    },
  },
  swap: {
    wgsl: `@group(0) @binding(0) var<storage, read_write> a : array<u32>;
@group(0) @binding(1) var<storage, read_write> b : array<u32>;
${kernelHead}
  if (i < min(arrayLength(&a), arrayLength(&b))) { let old = a[i]; a[i] = b[i]; b[i] = old; }
}`,
    bindings: [{ type: "storage", min: 4 }, { type: "storage", min: 4 }],
    run: ([a, b], invocations) => {
      for (let i = 0; i < globalThis.Math.min(invocations, a.length, b.length); i += 1) [a[i], b[i]] = [b[i], a[i]];
    },
  },
};
export const kernel = (name) => kernels[name].wgsl;
const kernelOf = (code) => globalThis.Object.values(kernels).find((k) => k.wgsl === code);

// The state of the fake's binding objects. A layout holds its buffer
// entries by binding, `null` where the fake does not know them, and the
// pipeline an automatic layout belongs to; a group its layout and its
// resources by binding.
const fakeLayouts = new globalThis.WeakMap();
const fakePipelineLayouts = new globalThis.WeakMap();
const fakeGroups = new globalThis.WeakMap();
const fakePipelines = new globalThis.WeakMap();
const fakeQueries = new globalThis.WeakMap();
const STORAGE = 128;
const UNIFORM = 64;
const INDIRECT = 256;
const QUERY_RESOLVE = 512;

const boundSize = (s, offset, size) => size ?? globalThis.Math.max(0, s.size - offset);

// "createBindGroup" for one buffer entry.
const bindingValid = (device, entry, { s, offset, size }) => {
  const bound = boundSize(s, offset, size);
  if (!s.valid || s.device !== device || bound === 0 || offset + bound > s.size || bound < entry.min) return false;
  if (entry.type === "uniform") return (s.usage & UNIFORM) !== 0 && bound <= limitDefaults.maxUniformBufferBindingSize && offset % limitDefaults.minUniformBufferOffsetAlignment === 0;
  return (s.usage & STORAGE) !== 0 && bound <= limitDefaults.maxStorageBufferBindingSize && bound % 4 === 0 && offset % limitDefaults.minStorageBufferOffsetAlignment === 0;
};

// Two layouts are group-equivalent: the same entries, and both of the same
// pipeline's automatic layout or neither of one.
const equivalent = (a, b) =>
  a === b || (a.owner === b.owner && a.entries.size === b.entries.size && [...a.entries].every(([k, x]) => {
    const y = b.entries.get(k);
    return y !== undefined && x.type === y.type && x.min === y.min && x.dynamic === y.dynamic;
  }));

// A dispatch's checks and its bound ranges: "Validate encoder bind groups",
// the usage scope (an indirect buffer is read in it) and the aliasing of
// writable ranges. `null` when one is unsatisfied.
const dispatchRanges = (kernel, layout, group, offsets, indirect) => {
  if (layout === undefined || group === undefined || !group.valid || !equivalent(group.layout, layout)) return null;
  const ranges = kernel.bindings.map((binding, k) => {
    const { s, offset, size } = group.resources.get(k);
    const start = offset + (offsets.get(k) ?? 0);
    return { s, start, length: boundSize(s, start, size), type: binding.type, min: binding.min };
  });
  if (ranges.some((r) => r.length < r.min)) return null;
  const writes = (r) => r.type === "storage";
  for (const a of ranges) {
    if (writes(a) && a.s === indirect) return null;
    for (const b of ranges) {
      if (a === b || a.s !== b.s) continue;
      if (writes(a) !== writes(b)) return null;
      if (writes(a) && a.start < b.start + b.length && b.start < a.start + a.length) return null;
    }
  }
  return ranges;
};
const runKernel = (kernel, ranges, [x, y, z]) => {
  kernel.run(ranges.map((r) => new globalThis.Uint32Array(r.s.storage.buffer, r.start, r.length >> 2)), 4 * x * y * z);
};

const renderLog = [];
const shown = (arg) => {
  if (arg === null) return "null";
  if (arg === undefined) return "undefined";
  if (globalThis.Array.isArray(arg)) return `[${arg.map(shown).join(",")}]`;
  if (typeof arg === "object") return arg.label !== undefined ? `<${arg.label}>` : globalThis.JSON.stringify(arg);
  return globalThis.String(arg);
};
const logged = (name, args) => {
  renderLog.push(`${name}(${args.map(shown).join(", ")})`);
};
// The commands a render pass and a render bundle encoder share; `invalid`
// marks the encoding invalid, as a draw with no pipeline does.
const renderEncoder = (label, invalid) => {
  const e = { label: label ?? "" };
  let pipelineSet = false;
  e.setPipeline = (p) => {
    pipelineSet = true;
    logged("setPipeline", [p]);
  };
  for (const name of ["setBindGroup", "setVertexBuffer", "setIndexBuffer", "pushDebugGroup", "popDebugGroup", "insertDebugMarker"]) e[name] = (...args) => logged(name, args);
  for (const name of ["draw", "drawIndexed", "drawIndirect", "drawIndexedIndirect"])
    e[name] = (...args) => {
      if (!pipelineSet) invalid();
      logged(name, args);
    };
  e.setImmediates = (rangeOffset, data, dataOffset = 0, size = undefined) => {
    const per = data instanceof globalThis.ArrayBuffer || data instanceof globalThis.DataView ? 1 : data.BYTES_PER_ELEMENT;
    const available = data.byteLength / per;
    const contents = size === undefined ? available - dataOffset : size;
    if (dataOffset + contents > available || (contents * per) % 4 !== 0) throw operationError("the immediate data is outside its source");
    logged("setImmediates", [rangeOffset, contents * per]);
  };
  return e;
};

const fakeDevice = (adapter, descriptor) => {
  const compatibility = adapter.compatibility === true && !(descriptor?.requiredFeatures ?? []).includes("core-features-and-limits");
  let resolveLost = null;
  const device = {
    features: new globalThis.Set(descriptor?.requiredFeatures ?? []),
    limits: globalThis.Object.freeze({ ...limitDefaults }),
    adapterInfo: adapter.info,
    queue: { label: descriptor?.defaultQueue?.label ?? "" },
    label: descriptor?.label ?? "",
    lost: new globalThis.Promise((done) => (resolveLost = done)),
  };
  // Every buffer the device made: `destroy` unmaps each, as the
  // specification's device destruction does.
  const buffers = [];
  device.destroy = () => {
    for (const b of buffers) b.unmap();
    resolveLost(lostInfo("destroyed", "the device was destroyed"));
  };
  // The error scopes: a stack of `{ filter, error }`, each keeping the first
  // error of its filter that a call reports.
  const scopes = [];
  device.pushErrorScope = (filter) => {
    scopes.push({ filter, error: null });
  };
  device.popErrorScope = () => {
    const scope = scopes.pop();
    if (scope === undefined) return globalThis.Promise.reject(new globalThis.DOMException("the error scope stack is empty", "OperationError"));
    return globalThis.Promise.resolve(scope.error);
  };
  // The device is an event target of `uncapturederror` only: an error no
  // scope of its filter takes is dispatched there, on a microtask (a
  // browser dispatches it on a task).
  const eventListeners = [];
  device.addEventListener = (type, listener) => {
    if (type === "uncapturederror") eventListeners.push(listener);
  };
  device.dispatchEvent = (event) => {
    if (event.type === "uncapturederror") for (const listener of eventListeners.slice()) listener.call(device, event);
    return true;
  };
  const report = (filter, error) => {
    for (let i = scopes.length - 1; i >= 0; i -= 1) {
      if (scopes[i].filter !== filter) continue;
      if (scopes[i].error === null) scopes[i].error = error;
      return;
    }
    globalThis.queueMicrotask(() => device.dispatchEvent({ type: "uncapturederror", error }));
  };
  deviceReports.set(device, report);
  // Two of the specification's sampler rules, enough for the fixtures.
  device.createSampler = (descriptor) => {
    const d = descriptor ?? {};
    const min = d.lodMinClamp ?? 0;
    const max = d.lodMaxClamp ?? 32;
    const anisotropic = (d.maxAnisotropy ?? 1) > 1;
    const linear = d.magFilter === "linear" && d.minFilter === "linear" && d.mipmapFilter === "linear";
    if (min < 0 || max < min || (anisotropic && !linear)) report("validation", new globalThis.GPUValidationError("invalid sampler descriptor"));
    return { label: d.label ?? "" };
  };
  // Buffers and the queue (docs/design/webgpu.md §7, §8.3): the
  // specification's content-timeline throws and device-timeline validation
  // that the fixtures reach, over plain storage. A buffer's own state is
  // in `fakeBuffers`, never on the object the page holds.
  device.createBuffer = (descriptor) => {
    const size = descriptor.size;
    const usage = descriptor.usage;
    const atCreation = descriptor.mappedAtCreation === true;
    if (atCreation && size % 4 !== 0) throw new globalThis.RangeError("a buffer mapped at creation needs a size that is a multiple of 4");
    let valid = usage !== 0 && (usage & ~1023) === 0 && size <= limitDefaults.maxBufferSize;
    if ((usage & MAP_READ) !== 0 && (usage & ~(MAP_READ | COPY_DST)) !== 0) valid = false;
    if ((usage & MAP_WRITE) !== 0 && (usage & ~(MAP_WRITE | COPY_SRC)) !== 0) valid = false;
    if (!valid) report("validation", new globalThis.GPUValidationError("invalid buffer descriptor"));
    const s = { valid, size, usage, storage: new globalThis.Uint8Array(valid || atCreation ? size : 0), mapState: "unmapped", pending: null, mode: 0, offset: 0, length: 0, ranges: [], destroyed: false, device };
    const buffer = {
      label: descriptor.label ?? "",
      size,
      usage,
    };
    globalThis.Object.defineProperty(buffer, "mapState", { get: () => s.mapState });
    fakeBuffers.set(buffer, s);
    buffers.push(buffer);
    if (atCreation) {
      s.mapState = "mapped";
      s.mode = MAP_WRITE;
      s.length = size;
    }
    const endMapping = () => {
      for (const r of s.ranges) {
        if (s.mode !== MAP_READ && s.valid) s.storage.set(new globalThis.Uint8Array(r.storage), r.offset);
        r.storage.transfer();
      }
      s.ranges = [];
      s.mapState = "unmapped";
    };
    buffer.mapAsync = (mode, offset = 0, rangeSize = undefined) => {
      if (s.pending !== null) return globalThis.Promise.reject(operationError("a map of the buffer is pending"));
      const length = rangeSize === undefined ? globalThis.Math.max(0, size - offset) : rangeSize;
      const invalid = !s.valid || s.destroyed || s.mapState !== "unmapped" || (mode !== MAP_READ && mode !== MAP_WRITE) || (mode & usage) === 0 || offset % 8 !== 0 || length % 4 !== 0 || offset + length > size;
      if (invalid) {
        report("validation", new globalThis.GPUValidationError("invalid mapAsync"));
        return globalThis.Promise.reject(operationError("mapAsync failed validation"));
      }
      s.mapState = "pending";
      return new globalThis.Promise((resolve, reject) => {
        const pending = { reject };
        s.pending = pending;
        const settle = () => {
          if (s.pending !== pending) return;
          s.pending = null;
          s.mapState = "mapped";
          s.mode = mode;
          s.offset = offset;
          s.length = length;
          resolve(undefined);
        };
        // Under "maps-held" the map stays pending until `releaseMaps`, so an
        // unmap or a destroy meanwhile rejects it with `AbortError`.
        if (holdMaps) heldFakeMaps.push(settle);
        else globalThis.queueMicrotask(settle);
      });
    };
    buffer.getMappedRange = (offset = 0, rangeSize = undefined) => {
      const length = rangeSize === undefined ? globalThis.Math.max(0, size - offset) : rangeSize;
      if (s.mapState !== "mapped") throw operationError("the buffer is not mapped");
      if (offset % 8 !== 0 || length % 4 !== 0 || offset < s.offset || offset + length > s.offset + s.length) throw operationError("the range is outside the mapping");
      if (s.ranges.some((r) => offset < r.offset + r.length && r.offset < offset + length)) throw operationError("the range overlaps another");
      const storage = new globalThis.ArrayBuffer(length);
      new globalThis.Uint8Array(storage).set(s.storage.subarray(offset, offset + length));
      s.ranges.push({ offset, length, storage });
      return storage;
    };
    buffer.unmap = () => {
      if (s.pending !== null) {
        const pending = s.pending;
        s.pending = null;
        s.mapState = "unmapped";
        pending.reject(abortError("the buffer was unmapped while its map was pending"));
      } else if (s.mapState === "mapped") endMapping();
    };
    buffer.destroy = () => {
      buffer.unmap();
      s.destroyed = true;
    };
    return buffer;
  };
  device.queue.writeBuffer = (buffer, bufferOffset, data, dataOffset = 0, size = undefined) => {
    const whole = data instanceof globalThis.ArrayBuffer || (globalThis.SharedArrayBuffer !== undefined && data instanceof globalThis.SharedArrayBuffer);
    const per = whole || data instanceof globalThis.DataView ? 1 : data.BYTES_PER_ELEMENT;
    const dataSize = data.byteLength / per;
    if (dataOffset > dataSize) throw operationError("dataOffset is past the data");
    const contents = size === undefined ? dataSize - dataOffset : size;
    if (dataOffset + contents > dataSize || (contents * per) % 4 !== 0) throw operationError("the data range is outside the data or not a multiple of 4 bytes");
    const bytes = contents * per;
    const s = fakeBuffers.get(buffer);
    if (s === undefined || !s.valid || s.destroyed || s.mapState !== "unmapped" || (s.usage & COPY_DST) === 0 || bufferOffset % 4 !== 0 || bufferOffset + bytes > s.size) {
      report("validation", new globalThis.GPUValidationError("invalid writeBuffer"));
      return;
    }
    const start = (whole ? 0 : data.byteOffset) + dataOffset * per;
    s.storage.set(new globalThis.Uint8Array(whole ? data : data.buffer, start, bytes), bufferOffset);
  };
  // Shaders, pipelines, bind groups, query sets, textures and command
  // encoders (docs/design/webgpu.md §4, §6.2): enough of their shapes and
  // validation for the fixtures. The fake runs no shader: a dispatch
  // encodes nothing, and a fixture that needs the GPU's answer reads it
  // under `test-webgpu`. Copies and clears run when their command buffer
  // is submitted, as on a GPU.
  const plainObject = (label) => ({ label: label ?? "" });
  // WGSL as the fake sees it: any source with a `fn`; an entry point
  // exists when its `fn` does.
  const wgslValid = (code) => /\bfn\b/.test(code);
  const hasEntry = (code, entry) => entry === undefined || new globalThis.RegExp(`\\bfn\\s+${entry}\\b`).test(code);
  device.createShaderModule = (descriptor) => {
    const valid = wgslValid(descriptor.code);
    if (!valid) report("validation", new globalThis.GPUValidationError("invalid WGSL"));
    const module = plainObject(descriptor.label);
    module.getCompilationInfo = () =>
      globalThis.Promise.resolve({ messages: valid ? [] : [{ message: "expected a declaration", type: "error", lineNum: 1, linePos: 1, offset: 0, length: descriptor.code.length }] });
    fakeModules.set(module, descriptor.code);
    return module;
  };
  device.createBindGroupLayout = (descriptor) => {
    const layout = plainObject(descriptor.label);
    const entries = globalThis.Array.from(descriptor.entries, ({ binding, buffer }) => [binding, buffer === undefined ? null : { type: buffer.type ?? "uniform", min: buffer.minBindingSize ?? 0, dynamic: buffer.hasDynamicOffset === true }]);
    fakeLayouts.set(layout, { owner: null, entries: new globalThis.Map(entries) });
    return layout;
  };
  device.createPipelineLayout = (descriptor) => {
    const layout = plainObject(descriptor.label);
    fakePipelineLayouts.set(layout, globalThis.Array.from(descriptor.bindGroupLayouts, (l) => fakeLayouts.get(l)));
    return layout;
  };
  // The layout's entries, each with one resource of the descriptor, and
  // the rules of a buffer binding; a layout or a resource of another kind
  // is taken as it is.
  device.createBindGroup = (descriptor) => {
    const group = plainObject(descriptor.label);
    const layout = fakeLayouts.get(descriptor.layout);
    if (layout === undefined) return group;
    const resources = new globalThis.Map();
    let valid = layout.entries.size === descriptor.entries.length;
    for (const { binding, resource } of descriptor.entries) {
      const entry = layout.entries.get(binding);
      if (entry === undefined || resources.has(binding)) valid = false;
      const whole = fakeBuffers.get(resource);
      const bound = whole !== undefined ? { s: whole, offset: 0, size: undefined } : { s: fakeBuffers.get(resource.buffer), offset: resource.offset ?? 0, size: resource.size };
      resources.set(binding, bound);
      if (entry && (bound.s === undefined || !bindingValid(device, entry, bound))) valid = false;
    }
    if (!valid) report("validation", new globalThis.GPUValidationError("invalid bind group"));
    fakeGroups.set(group, { valid, layout, resources });
    return group;
  };
  const pipelineValid = (descriptor) => {
    const code = fakeModules.get(descriptor.compute.module);
    return code !== undefined && wgslValid(code) && hasEntry(code, descriptor.compute.entryPoint);
  };
  const pipeline = (descriptor) => {
    const p = plainObject(descriptor.label);
    const known = descriptor.compute === undefined ? undefined : kernelOf(fakeModules.get(descriptor.compute.module));
    if (known !== undefined) {
      const automatic = { owner: p, entries: new globalThis.Map(known.bindings.map(({ type, min }, k) => [k, { type, min, dynamic: false }])) };
      fakePipelines.set(p, { kernel: known, layout: descriptor.layout === "auto" ? automatic : fakePipelineLayouts.get(descriptor.layout)[0] });
    }
    p.getBindGroupLayout = (index) => {
      if (index >= (known === undefined ? limitDefaults.maxBindGroups : 1)) report("validation", new globalThis.GPUValidationError("no bind group at that index"));
      const layout = plainObject("");
      if (known !== undefined && index === 0) fakeLayouts.set(layout, fakePipelines.get(p).layout);
      return layout;
    };
    return p;
  };
  device.createComputePipeline = (descriptor) => {
    if (!pipelineValid(descriptor)) report("validation", new globalThis.GPUValidationError("invalid compute pipeline"));
    return pipeline(descriptor);
  };
  device.createComputePipelineAsync = (descriptor) =>
    pipelineValid(descriptor)
      ? globalThis.Promise.resolve(pipeline(descriptor))
      : globalThis.Promise.reject(new globalThis.GPUPipelineError("invalid compute pipeline", { reason: "validation" }));
  device.createQuerySet = (descriptor) => {
    if (descriptor.type === "timestamp" && !device.features.has("timestamp-query")) throw new globalThis.TypeError("timestamp-query is not enabled");
    const q = plainObject(descriptor.label);
    q.type = descriptor.type;
    q.count = descriptor.count;
    const s = { valid: descriptor.count <= 4096, destroyed: false, device, count: descriptor.count, type: descriptor.type, results: new globalThis.BigUint64Array(globalThis.Math.min(descriptor.count, 4096)) };
    if (!s.valid) report("validation", new globalThis.GPUValidationError("a query set holds 4096 queries at most"));
    fakeQueries.set(q, s);
    q.destroy = () => {
      s.destroyed = true;
    };
    return q;
  };
  device.createTexture = (descriptor) => {
    const size = descriptor.size;
    const t = plainObject(descriptor.label);
    t.width = size.width ?? size[0];
    t.height = size.height ?? size[1] ?? 1;
    t.depthOrArrayLayers = size.depthOrArrayLayers ?? size[2] ?? 1;
    t.mipLevelCount = descriptor.mipLevelCount ?? 1;
    t.sampleCount = descriptor.sampleCount ?? 1;
    t.dimension = descriptor.dimension ?? "2d";
    t.format = descriptor.format;
    t.usage = descriptor.usage;
    // The specification's createTexture: on a device without
    // "core-features-and-limits", the given binding view dimension, or one
    // derived from the dimension and the array layer count.
    if (compatibility) {
      const derived = t.dimension === "1d" ? "1d" : t.dimension === "3d" ? "3d" : t.depthOrArrayLayers === 1 ? "2d" : "2d-array";
      t.textureBindingViewDimension = descriptor.textureBindingViewDimension ?? derived;
    }
    const s = { valid: true, destroyed: false, device, dimension: t.dimension, size: extentOf(size), mips: t.mipLevelCount, samples: t.sampleCount, format: t.format, usage: t.usage, viewFormats: [...(descriptor.viewFormats ?? [])], levels: new globalThis.Map() };
    s.valid = textureValid(s);
    if (!s.valid) report("validation", new globalThis.GPUValidationError("invalid texture descriptor"));
    fakeTextures.set(t, s);
    t.destroy = () => {
      s.destroyed = true;
    };
    t.createView = (viewDescriptor) => {
      const v = resolveView(s, viewDescriptor ?? {});
      if (!v.valid) report("validation", new globalThis.GPUValidationError("invalid texture view"));
      const view = plainObject(viewDescriptor?.label);
      fakeViewTexture.set(view, t);
      fakeViews.set(view, v);
      return view;
    };
    return t;
  };
  device.createCommandEncoder = (descriptor) => {
    const commands = [];
    // The buffers and textures the commands use, checked again at submit.
    const used = [];
    let invalid = false;
    const encoder = plainObject(descriptor?.label);
    encoder.copyBufferToBuffer = (...args) => {
      const [source, sourceOffset, destination, destinationOffset, size] = args.length >= 4 ? args : [args[0], 0, args[1], 0, args[2]];
      const from = fakeBuffers.get(source);
      const length = size === undefined ? from.size - sourceOffset : size;
      const to = fakeBuffers.get(destination);
      if (length % 4 !== 0 || sourceOffset % 4 !== 0 || destinationOffset % 4 !== 0) invalid = true;
      // The specification's other copy rules at encoding: both buffers valid
      // to use with the device, distinct, with COPY_SRC and COPY_DST, and the
      // copy inside each. A destroyed buffer is refused at submit.
      if (!from.valid || !to.valid || from.device !== device || to.device !== device || source === destination) invalid = true;
      used.push(from, to);
      if ((from.usage & COPY_SRC) === 0 || (to.usage & COPY_DST) === 0) invalid = true;
      if (sourceOffset + length > from.size || destinationOffset + length > to.size) invalid = true;
      commands.push(() => fakeBuffers.get(destination).storage.set(from.storage.subarray(sourceOffset, sourceOffset + length), destinationOffset));
    };
    encoder.clearBuffer = (buffer, offset = 0, size = undefined) => {
      const s = fakeBuffers.get(buffer);
      const length = size === undefined ? s.size - offset : size;
      if (length % 4 !== 0 || offset % 4 !== 0) invalid = true;
      if (!s.valid || s.device !== device || (s.usage & COPY_DST) === 0 || offset + length > s.size) invalid = true;
      used.push(s);
      commands.push(() => s.storage.fill(0, offset, offset + length));
    };
    encoder.resolveQuerySet = (querySet, first, count, destination, offset) => {
      const q = fakeQueries.get(querySet);
      const b = fakeBuffers.get(destination);
      if (!q.valid || q.device !== device || !b.valid || b.device !== device || (b.usage & QUERY_RESOLVE) === 0) invalid = true;
      if (first >= q.count || first + count > q.count || offset % 256 !== 0 || offset + 8 * count > b.size) invalid = true;
      used.push(q, b);
      commands.push(() => b.storage.set(new globalThis.Uint8Array(q.results.buffer, first * 8, count * 8), offset));
    };
    // A texel copy between a buffer and a texture: "validating
    // GPUTexelCopyBufferInfo", the buffer's usage, and the layout.
    const texelCopy = (bufferInfo, bufferUsage, textureInfo, textureUsage, copySize, run) => {
      const side = copySide(textureInfo);
      const b = fakeBuffers.get(bufferInfo.buffer);
      const size = extentOf(copySize);
      const layout = { offset: bufferInfo.offset, bytesPerRow: bufferInfo.bytesPerRow, rowsPerImage: bufferInfo.rowsPerImage };
      used.push(b, side.s);
      if (fakeStale(textureInfo.texture) || !b.valid || b.device !== device || side.s.device !== device || (b.usage & bufferUsage) === 0) invalid = true;
      if ((layout.bytesPerRow ?? 0) % 256 !== 0 || !layoutValid(side, layout, b.size, size, textureUsage, true)) invalid = true;
      commands.push(() => run(b.storage, side, layout, size));
    };
    encoder.copyBufferToTexture = (source, destination, copySize) => texelCopy(source, COPY_SRC, destination, TEXTURE_COPY_DST, copySize, linearToTexture);
    encoder.copyTextureToBuffer = (source, destination, copySize) =>
      texelCopy(destination, COPY_DST, source, TEXTURE_COPY_SRC, copySize, (storage, side, layout, size) => textureToLinear(side, storage, layout, size));
    encoder.copyTextureToTexture = (source, destination, copySize) => {
      const from = copySide(source);
      const to = copySide(destination);
      const size = extentOf(copySize);
      used.push(from.s, to.s);
      if (fakeStale(source.texture) || fakeStale(destination.texture) || from.s.device !== device || to.s.device !== device) invalid = true;
      if (!sideValid(from, size) || !sideValid(to, size) || (from.s.usage & TEXTURE_COPY_SRC) === 0 || (to.s.usage & TEXTURE_COPY_DST) === 0) invalid = true;
      if (from.s.samples !== to.s.samples || plainFormat(from.s.format) !== plainFormat(to.s.format) || sidesOverlap(from, to, size)) invalid = true;
      if (depthFormats.includes(from.s.format) && (from.aspect !== "all" || to.aspect !== "all")) invalid = true;
      // Two distinct subresources, so the rows go through a packed copy.
      commands.push(() => {
        const layout = { bytesPerRow: size.width * (texelBytes[from.s.format] ?? 0), rowsPerImage: size.height };
        const packed = new globalThis.Uint8Array(layout.bytesPerRow * size.height * size.depth);
        textureToLinear(from, packed, layout, size);
        linearToTexture(packed, to, layout, size);
      });
    };
    encoder.pushDebugGroup = () => {};
    encoder.popDebugGroup = () => {};
    encoder.insertDebugMarker = () => {};
    encoder.beginComputePass = (passDescriptor) => {
      const pass = plainObject(passDescriptor?.label);
      for (const name of ["pushDebugGroup", "popDebugGroup", "insertDebugMarker", "end"]) pass[name] = () => {};
      let current = null;
      let bound = undefined;
      let offsets = new globalThis.Map();
      pass.setPipeline = (p) => {
        current = fakePipelines.get(p) ?? null;
      };
      // "setBindGroup", for the buffers of a layout the fake knows; the
      // offsets are a list, or part of a `Uint32Array`.
      pass.setBindGroup = (index, group, given = [], start = 0, length = given.length) => {
        if (index >= limitDefaults.maxBindGroups) invalid = true;
        const g = group === null ? undefined : fakeGroups.get(group);
        if (index === 0) bound = g;
        if (index === 0) offsets = new globalThis.Map();
        if (g === undefined) return;
        if (!g.valid) invalid = true;
        for (const r of g.resources.values()) if (r.s !== undefined) used.push(r.s);
        const dynamic = [...g.layout.entries].filter(([, entry]) => entry !== null && entry.dynamic).sort(([a], [b]) => a - b);
        const values = globalThis.Array.from(given).slice(start, start + length);
        if (dynamic.length !== values.length) invalid = true;
        else
          dynamic.forEach(([binding, entry], k) => {
            const { s, offset } = g.resources.get(binding);
            if (values[k] % 256 !== 0 || offset + values[k] + entry.min > s.size) invalid = true;
            if (index === 0) offsets.set(binding, values[k]);
          });
      };
      const dispatch = (indirect, counts) => {
        if (current === null) return;
        const { kernel: known, layout } = current;
        const ranges = dispatchRanges(known, layout, bound, offsets, indirect);
        if (ranges === null) invalid = true;
        else commands.push(() => runKernel(known, ranges, counts()));
      };
      pass.dispatchWorkgroups = (x, y = 1, z = 1) => {
        if (globalThis.Math.max(x, y, z) > limitDefaults.maxComputeWorkgroupsPerDimension) invalid = true;
        dispatch(undefined, () => [x, y, z]);
      };
      // Counts past the limit run nothing, and are no error.
      pass.dispatchWorkgroupsIndirect = (buffer, offset) => {
        const s = fakeBuffers.get(buffer);
        used.push(s);
        if (!s.valid || s.device !== device || (s.usage & INDIRECT) === 0 || offset % 4 !== 0 || offset + 12 > s.size) invalid = true;
        dispatch(s, () => {
          const counts = new globalThis.Uint32Array(s.storage.buffer, offset, 3);
          return counts.some((n) => n > limitDefaults.maxComputeWorkgroupsPerDimension) ? [0, 0, 0] : counts;
        });
      };
      pass.setImmediates = (rangeOffset, data, dataOffset = 0, size = undefined) => {
        const per = data instanceof globalThis.ArrayBuffer || data instanceof globalThis.DataView ? 1 : data.BYTES_PER_ELEMENT;
        const available = data.byteLength / per;
        const contents = size === undefined ? available - dataOffset : size;
        if (dataOffset + contents > available || (contents * per) % 4 !== 0) throw operationError("the immediate data is outside its source");
        if (rangeOffset + contents * per > limitDefaults.maxImmediateSize) invalid = true;
      };
      return pass;
    };
    encoder.beginRenderPass = (passDescriptor) => {
      for (const a of passDescriptor.colorAttachments ?? []) if (a !== null && (fakeStale(a.view) || fakeStale(a.resolveTarget))) invalid = true;
      const pass = renderEncoder(passDescriptor?.label, () => {
        invalid = true;
      });
      pass.end = () => {
        logged("end", []);
        if (active !== null) invalid = true;
      };
      for (const name of ["setViewport", "setScissorRect", "setBlendConstant", "setStencilReference"]) pass[name] = (...args) => logged(name, args);
      const queries = fakeQueries.get(passDescriptor.occlusionQuerySet);
      const written = new globalThis.Set();
      let active = null;
      if (queries !== undefined) {
        used.push(queries);
        if (!queries.valid || queries.device !== device || queries.type !== "occlusion") invalid = true;
      }
      pass.beginOcclusionQuery = (index) => {
        logged("beginOcclusionQuery", [index]);
        if (queries === undefined || index >= queries.count || written.has(index) || active !== null) invalid = true;
        written.add(index);
        active = index;
      };
      // No fragment passes: the fake draws none.
      pass.endOcclusionQuery = () => {
        logged("endOcclusionQuery", []);
        const index = active;
        if (index === null) invalid = true;
        else commands.push(() => (queries.results[index] = 0n));
        active = null;
      };
      pass.executeBundles = (bundles) => logged("executeBundles", [bundles.length]);
      return pass;
    };
    encoder.finish = (finishDescriptor) => {
      if (invalid) report("validation", new globalThis.GPUValidationError("invalid encoder"));
      const buffer = plainObject(finishDescriptor?.label);
      fakeCommands.set(buffer, { invalid, commands, used, submitted: false });
      return buffer;
    };
    return encoder;
  };
  // Render pipelines and render bundles (docs/design/webgpu.md §6.2):
  // their shapes, and a draw with no pipeline set, which the device
  // reports at `finish`. The fake rasterises nothing.
  const stageValid = (stage) => {
    const code = fakeModules.get(stage.module);
    return code !== undefined && wgslValid(code) && hasEntry(code, stage.entryPoint);
  };
  const renderValid = (descriptor) => stageValid(descriptor.vertex) && (descriptor.fragment === undefined || stageValid(descriptor.fragment));
  device.createRenderPipeline = (descriptor) => {
    if (!renderValid(descriptor)) report("validation", new globalThis.GPUValidationError("invalid render pipeline"));
    return pipeline(descriptor);
  };
  device.createRenderPipelineAsync = (descriptor) =>
    renderValid(descriptor)
      ? globalThis.Promise.resolve(pipeline(descriptor))
      : globalThis.Promise.reject(new globalThis.GPUPipelineError("invalid render pipeline", { reason: "validation" }));
  device.createRenderBundleEncoder = (descriptor) => {
    let invalid = false;
    const encoder = renderEncoder(descriptor.label, () => {
      invalid = true;
    });
    encoder.finish = (finishDescriptor) => {
      if (invalid) report("validation", new globalThis.GPUValidationError("invalid render bundle"));
      return plainObject(finishDescriptor?.label);
    };
    return encoder;
  };
  // The specification's submit validation: every command buffer valid and
  // not submitted before, and every buffer it uses alive; otherwise a
  // validation error, and nothing runs.
  device.queue.submit = (commandBuffers) => {
    const recorded = commandBuffers.map((b) => fakeCommands.get(b)).filter((r) => r !== undefined);
    if (recorded.some((r) => r.invalid || r.submitted || r.used.some((s) => s.destroyed))) {
      report("validation", new globalThis.GPUValidationError("invalid submit"));
      return;
    }
    for (const r of recorded) {
      r.submitted = true;
      for (const run of r.commands) run();
    }
  };
  // The data is copied at the call; a refused write is a validation error.
  device.queue.writeTexture = (destination, data, layout, copySize) => {
    const bytes = globalThis.ArrayBuffer.isView(data) ? new globalThis.Uint8Array(data.buffer, data.byteOffset, data.byteLength) : new globalThis.Uint8Array(data);
    const side = copySide(destination);
    const size = extentOf(copySize);
    if (side.s.device !== device || side.s.destroyed || !layoutValid(side, layout, bytes.byteLength, size, TEXTURE_COPY_DST, false)) {
      report("validation", new globalThis.GPUValidationError("invalid writeTexture"));
      return;
    }
    linearToTexture(bytes, side, layout, size);
  };
  // External images (docs/design/webgpu.md §8; ledger §6): the content-timeline
  // checks of the specification — a source another origin tainted, a copy
  // outside the source, a closed frame — and the destination's usage and
  // the copy's depth, reported to the device. No texel is copied.
  device.queue.copyExternalImageToTexture = (source, destination, copySize) => {
    const image = source.source;
    if (taintedMedia.has(image)) throw new globalThis.DOMException("the source is not origin-clean", "SecurityError");
    const size = mediaSize(image);
    const origin = source.origin ?? {};
    const x = origin.x ?? origin[0] ?? 0;
    const y = origin.y ?? origin[1] ?? 0;
    const width = copySize.width ?? copySize[0];
    const height = copySize.height ?? copySize[1] ?? 1;
    const layers = copySize.depthOrArrayLayers ?? copySize[2] ?? 1;
    if (x + width > size.width || y + height > size.height || layers > 1) throw operationError("the copy is outside the source");
    if (closedMedia(image)) throw new globalThis.DOMException("the source is closed", "InvalidStateError");
    const usage = destination.texture.usage;
    if ((usage & TEXTURE_RENDER_ATTACHMENT) === 0 || (usage & TEXTURE_COPY_DST) === 0) report("validation", new globalThis.GPUValidationError("the destination needs RENDER_ATTACHMENT and COPY_DST"));
  };
  // An import of the same source with the same colour space as the latest
  // one gives that texture again, as the specification lets a browser do.
  let lastImport = null;
  device.importExternalTexture = (descriptor) => {
    const source = descriptor.source;
    if (taintedMedia.has(source)) throw new globalThis.DOMException("the source is not origin-clean", "SecurityError");
    if (closedMedia(source)) throw new globalThis.DOMException("the frame is closed", "InvalidStateError");
    const colorSpace = descriptor.colorSpace ?? "srgb";
    if (lastImport !== null && lastImport.source === source && lastImport.colorSpace === colorSpace) return lastImport.texture;
    const texture = plainObject(descriptor.label);
    lastImport = { source, colorSpace, texture };
    return texture;
  };
  device.queue.onSubmittedWorkDone = () => globalThis.Promise.resolve(undefined);
  return device;
};

// ---- Canvas contexts (docs/design/webgpu.md §8; ledger §6) ----------------
//
// Where the page has no WebGPU canvas (happy-dom), a fake `webgpu` context:
// the three canvas formats, a transient usage refused with a `TypeError`,
// a view format of another format family reported to the device, an
// unconfigured `getCurrentTexture` refused with `InvalidStateError`, and one
// current texture per task and canvas size, made by the device. Where the
// page has no `OffscreenCanvas`, a fake one with the same context.
const canvasFormats = ["bgra8unorm", "rgba8unorm", "rgba16float"];
const fakeContexts = new globalThis.WeakMap();
// Canvas textures the fake has presented, and the texture each fake view
// views: an encoding that names one is invalid at `finish`, as a destroyed
// texture is on a GPU.
const fakeExpired = new globalThis.WeakSet();
const fakeViewTexture = new globalThis.WeakMap();
const fakeStale = (object) => object !== undefined && object !== null && (fakeExpired.has(object) || fakeExpired.has(fakeViewTexture.get(object)));
// Every write of a canvas's width or height, by canvas: a write that
// changes nothing counts too, as the specification replaces the drawing
// buffer on every set.
const sizeWrites = new globalThis.WeakMap();
const countSizeWrites = (canvas) => {
  if (sizeWrites.has(canvas)) return;
  sizeWrites.set(canvas, 0);
  for (const name of ["width", "height"]) {
    let owner = canvas;
    let descriptor;
    while (owner !== null && (descriptor = globalThis.Object.getOwnPropertyDescriptor(owner, name)) === undefined) owner = globalThis.Object.getPrototypeOf(owner);
    let value = canvas[name];
    const get = descriptor?.get ? () => descriptor.get.call(canvas) : () => value;
    const set = descriptor?.set ? (v) => descriptor.set.call(canvas, v) : (v) => (value = v);
    globalThis.Object.defineProperty(canvas, name, {
      configurable: true,
      get,
      set: (v) => {
        sizeWrites.set(canvas, sizeWrites.get(canvas) + 1);
        set(v);
      },
    });
  }
};
const fakeContext = (canvas) => {
  let config = null;
  let current = null;
  let currentSize = -1;
  countSizeWrites(canvas);
  const context = { canvas };
  context.configure = (c) => {
    if (!canvasFormats.includes(c.format)) throw new globalThis.TypeError(`${c.format} is not a canvas format`);
    if (((c.usage ?? 16) & 32) !== 0) throw new globalThis.TypeError("a canvas texture cannot be transient");
    const views = c.viewFormats ?? [];
    if (views.some((f) => f.replace("-srgb", "") !== c.format.replace("-srgb", ""))) reportOn(c.device, "invalid view format");
    config = { device: c.device, format: c.format, usage: c.usage ?? 16, viewFormats: [...views], colorSpace: c.colorSpace ?? "srgb", toneMapping: { mode: c.toneMapping?.mode ?? "standard" }, alphaMode: c.alphaMode ?? "opaque" };
    current = null;
  };
  context.unconfigure = () => {
    config = null;
    current = null;
  };
  context.getConfiguration = () => (config === null ? null : { ...config, viewFormats: [...config.viewFormats], toneMapping: { ...config.toneMapping } });
  context.getCurrentTexture = () => {
    if (config === null) throw new globalThis.DOMException("the context is not configured", "InvalidStateError");
    const size = sizeWrites.get(canvas);
    if (current === null || currentSize !== size) {
      if (current !== null) fakeExpired.add(current);
      current = config.device.createTexture({ size: [canvas.width, canvas.height], format: config.format, usage: config.usage });
      currentSize = size;
      const presented = current;
      globalThis.setTimeout(() => {
        fakeExpired.add(presented);
        if (current === presented) current = null;
      }, 0);
    }
    return current;
  };
  return context;
};
// The kind of context each canvas has: a canvas keeps the first kind it
// gave, and a request for another kind is null, as HTML specifies.
const contextKinds = new globalThis.WeakMap();
const contextOfKind = (canvas, kind, make) => {
  const had = contextKinds.get(canvas);
  if (had !== undefined && had !== kind) return null;
  const context = make();
  if (context !== null && context !== undefined) contextKinds.set(canvas, kind);
  return context ?? null;
};
const bitmapContexts = new globalThis.WeakMap();
const bitmapContext = (canvas) => {
  let context = bitmapContexts.get(canvas);
  if (context === undefined) {
    context = { canvas, transferFromImageBitmap: () => undefined };
    bitmapContexts.set(canvas, context);
  }
  return context;
};
const webgpuContext = (canvas) => {
  let context = fakeContexts.get(canvas);
  if (context === undefined) {
    context = fakeContext(canvas);
    fakeContexts.set(canvas, context);
  }
  return context;
};
let canvasesFaked = false;
const fakeCanvases = () => {
  if (canvasesFaked) return;
  canvasesFaked = true;
  const element = globalThis.HTMLCanvasElement;
  if (element !== undefined) {
    const getContext = element.prototype.getContext;
    element.prototype.getContext = function (kind, ...rest) {
      if (kind === "webgpu") return contextOfKind(this, kind, () => webgpuContext(this));
      if (kind === "bitmaprenderer") return contextOfKind(this, kind, () => bitmapContext(this));
      return contextOfKind(this, kind, () => (getContext === undefined ? null : getContext.call(this, kind, ...rest)));
    };
  }
  // happy-dom's own OffscreenCanvas, where it has one, gives no `webgpu` context.
  globalThis.OffscreenCanvas = FakeOffscreenCanvas;
};
function FakeOffscreenCanvas(width, height) {
  this.width = width;
  this.height = height;
}
FakeOffscreenCanvas.prototype.getContext = function (kind) {
  if (kind === "webgpu") return contextOfKind(this, kind, () => webgpuContext(this));
  if (kind === "bitmaprenderer") return contextOfKind(this, kind, () => bitmapContext(this));
  return null;
};
// A validation error a fake device reports into its innermost scope.
const deviceReports = new globalThis.WeakMap();
const reportOn = (device, message) => {
  const report = deviceReports.get(device);
  if (report !== undefined) report("validation", new globalThis.GPUValidationError(message));
};

// The three error classes of a scope, where the host has none (the fake's).
function FakeValidationError(message) {
  this.message = message;
}
function FakeOutOfMemoryError(message) {
  this.message = message;
}
function FakeInternalError(message) {
  this.message = message;
}
function FakePipelineError(message, options) {
  this.message = message;
  this.reason = options.reason;
}
// Printed as a browser prints its own.
FakePipelineError.prototype.toString = function () {
  return `GPUPipelineError: ${this.message}`;
};

const fakeAdapter = (options) => {
  const adapter = {
    // An adapter asked for at the compatibility feature level makes
    // compatibility-mode devices unless one asks for core features.
    compatibility: options?.featureLevel === "compatibility",
    features: new globalThis.Set(moreFeatures ? [...adapterFeatures, "depth32float-stencil8"] : adapterFeatures),
    limits: globalThis.Object.freeze({ ...limitDefaults }),
    info: globalThis.Object.freeze({ vendor: "beni", architecture: "fake", device: "", description: "", subgroupMinSize: 4, subgroupMaxSize: 128, isFallbackAdapter: false }),
  };
  adapter.requestDevice = (descriptor) => globalThis.Promise.resolve(fakeDevice(adapter, descriptor));
  return adapter;
};

const fakeGpu = () => ({
  requestAdapter: (options) => globalThis.Promise.resolve(fakeAdapter(options)),
  getPreferredCanvasFormat: () => "bgra8unorm",
  wgslLanguageFeatures: new globalThis.Set(["readonly_and_readwrite_storage_textures", "packed_4x8_integer_dot_product"]),
});

// ---- Faults ---------------------------------------------------------------

// Every answer the host was asked for, for `later` to wait on: requests,
// pops, and the loss of a device the page destroyed.
const hostAnswers = [];
const asked = (promise) => {
  hostAnswers.push(promise);
  return promise;
};

// Requests held since "requests-held", newest last: the host is not asked
// until `releaseRequest` says how the request settles, so a refusal
// injected there is the only answer it gets, on either host.
let holdRequests = false;
const heldRequests = [];
const holding = (call) => {
  if (!holdRequests) return asked(call());
  return new globalThis.Promise((resolve, reject) => heldRequests.push({ call, resolve, reject }));
};

// The devices whose `lost` the fixture settles, whose loss nobody waits for
// in `later`.
const controlledDevices = new globalThis.WeakSet();

// Every device made since "lost-controlled", newest last, with what
// settles its injected `lost`.
const controlled = [];
let controlLoss = false;

// The scope faults of the scenario: per filter, what a pop of that filter
// gives in place of the host's answer (the host's pop is made all the
// same, so its stack stays balanced); whether pops are held until
// `releasePops`; whether `createSampler` throws. And how many times each
// native method of a device was called.
let popFaults = {};
let holdPops = false;
let pushThrowsAt = 0;
let createThrows = false;
let moreFeatures = false;
// The buffer and queue faults of the scenario, by the native call they
// replace; whether map outcomes are held until `releaseMaps`.
let bufferFaults = {};
let holdMaps = false;
const heldMaps = [];
// The fake host's own pending maps, held under "maps-held".
const heldFakeMaps = [];
const held = [];
const callCounts = {};

// Wrap `method` of `object` with `wrap(original, ...args)`.
const wrap = (object, method, wrapper) => {
  const original = object[method];
  object[method] = function (...args) {
    return wrapper.call(this, original, ...args);
  };
};

// A fault on the device request of every adapter `requestAdapter` gives:
// the first request of each meets it, and any later one is the host's.
const onAdapters = (gpu, fault, once = true) =>
  wrap(gpu, "requestAdapter", function (original, ...args) {
    return original.apply(this, args).then((adapter) => {
      if (adapter !== null) {
        let met = false;
        wrap(adapter, "requestDevice", function (request, ...rest) {
          if (met) return request.apply(this, rest);
          met = once;
          return fault.call(this, request, ...rest);
        });
      }
      return adapter;
    });
  });

const faults = {
  none: () => {},
  // Shaders, pipelines and passes (ledger §3, §5): an asynchronous
  // pipeline rejected with what is not a `GPUPipelineError`, compilation
  // messages rejected, and immediate data the host refuses after the
  // engine's checks passed.
  // A pipeline the host refuses for an internal reason, and a
  // GPUPipelineError of a reason outside the pin.
  "pipeline-internal": () => {
    bufferFaults.pipeline = () => globalThis.Promise.reject(new globalThis.GPUPipelineError("injected internal failure", { reason: "internal" }));
  },
  "pipeline-unknown-reason": () => {
    bufferFaults.pipeline = () => {
      // A genuine GPUPipelineError, its reason shadowed by one outside the pin.
      const error = new globalThis.GPUPipelineError("injected unknown reason", { reason: "internal" });
      globalThis.Object.defineProperty(error, "reason", { value: "exploded" });
      return globalThis.Promise.reject(error);
    };
  },
  // A host without setImmediates on its compute passes.
  "immediates-missing": () => {
    bufferFaults.noImmediates = true;
  },
  // The adapter offers BC compression (the fake's own adapter only), and
  // the native format check of createTexture refuses it anyway.
  "adapter-bc": (gpu) => {
    if (native()) return;
    wrap(gpu, "requestAdapter", function (original, ...args) {
      return original.apply(this, args).then((adapter) => {
        if (adapter !== null) adapter.features.add("texture-compression-bc");
        return adapter;
      });
    });
  },
  "texture-type-error": () => {
    bufferFaults.texture = () => {
      throw new globalThis.TypeError("injected format refusal");
    };
  },
  "pipeline-unlisted": () => {
    bufferFaults.pipeline = () => globalThis.Promise.reject(new globalThis.DOMException("injected unlisted pipeline failure", "AbortError"));
  },
  "compilation-rejected": () => {
    bufferFaults.compilation = () => globalThis.Promise.reject(new globalThis.DOMException("injected compilation failure", "AbortError"));
  },
  // Rendering (ledger §3, §5): the content timeline's `TypeError` of a format check
  // after the engine's own passed, an asynchronous render pipeline refused
  // as `internal` or with what is not a `GPUPipelineError`, and passes and
  // bundle encoders without `setImmediates`.
  "view-type-error": () => {
    bufferFaults.view = () => {
      throw new globalThis.TypeError("injected view format refusal");
    };
  },
  "render-type-error": () => {
    bufferFaults.render = () => {
      throw new globalThis.TypeError("injected render format refusal");
    };
  },
  "bundle-type-error": () => {
    bufferFaults.bundle = () => {
      throw new globalThis.TypeError("injected bundle format refusal");
    };
  },
  "render-pipeline-internal": () => {
    bufferFaults.renderAsync = () => globalThis.Promise.reject(new globalThis.GPUPipelineError("injected internal failure", { reason: "internal" }));
  },
  "render-pipeline-unlisted": () => {
    bufferFaults.renderAsync = () => globalThis.Promise.reject(new globalThis.DOMException("injected unlisted render pipeline failure", "AbortError"));
  },
  "render-pipeline-type-error": () => {
    bufferFaults.renderAsync = () => globalThis.Promise.reject(new globalThis.TypeError("injected render format refusal"));
  },
  "no-immediates": () => {
    bufferFaults.noImmediates = true;
  },
  // The adapter also offers `depth32float-stencil8` (the fake's only; a
  // native adapter offers what it has).
  // Canvas surfaces (ledger §6): no `webgpu` context, a configuration the host
  // refuses with a `TypeError` after the engine's checks, and a current
  // texture refused with what the ledger does not list.
  "context-null": () => {
    contextNull = true;
  },
  "configure-range": () => {
    bufferFaults.configure = () => {
      throw new globalThis.RangeError("injected unlisted configuration failure");
    };
  },
  "configure-spoofed": () => {
    bufferFaults.configure = () => {
      throw { name: "TypeError", message: "a plain object named TypeError" };
    };
  },
  "current-spoofed": () => {
    bufferFaults.current = () => {
      throw { name: "InvalidStateError", message: "a plain object named InvalidStateError" };
    };
  },
  "configure-type-error": () => {
    bufferFaults.configure = () => {
      throw new globalThis.TypeError("injected configuration refusal");
    };
  },
  "current-unlisted": () => {
    bufferFaults.current = () => {
      throw new globalThis.TypeError("injected unlisted current texture failure");
    };
  },
  "more-features": () => {
    moreFeatures = true;
  },
  "immediates-rejected": () => {
    bufferFaults.immediates = () => {
      throw new globalThis.DOMException("injected immediate refusal", "OperationError");
    };
  },
  // Spoofed failures (ledger §1, §7): a plain object named like the error
  // each buffer classifier documents is not that error, and an
  // unexpected class at mapped creation is not the allocation failure.
  "map-spoofed-abort": () => {
    bufferFaults.map = () => globalThis.Promise.reject({ name: "AbortError", message: "a plain object, not a DOMException" });
  },
  "map-spoofed-operation": () => {
    bufferFaults.map = () => globalThis.Promise.reject({ name: "OperationError", message: "a plain object, not a DOMException" });
  },
  "map-spoofed-range": () => {
    bufferFaults.map = () => globalThis.Promise.reject({ name: "RangeError", message: "a plain object, not a RangeError" });
  },
  "range-spoofed": () => {
    bufferFaults.range = () => {
      throw { name: "OperationError", message: "a plain object, not a DOMException" };
    };
  },
  "write-spoofed": () => {
    bufferFaults.write = () => {
      throw { name: "OperationError", message: "a plain object, not a DOMException" };
    };
  },
  "buffer-allocation-spoofed": () => {
    bufferFaults.createMapped = () => {
      throw { name: "RangeError", message: "a plain object, not a RangeError" };
    };
  },
  "buffer-allocation-unlisted": () => {
    bufferFaults.createMapped = () => {
      throw new globalThis.TypeError("injected unlisted creation failure");
    };
  },
  // Buffers and the queue (docs/design/webgpu.md §7, §8.3; ledger §3–§5).
  // The CPU memory of a buffer mapped at creation runs out.
  "buffer-allocation-fails": () => {
    bufferFaults.createMapped = () => {
      throw new globalThis.RangeError("injected mapped allocation failure");
    };
  },
  // A map the ledger documents as refused for its CPU memory, one it does
  // not document, and one that fails the device's validation: the request
  // asks the host for a range past the buffer's end, so both the scope
  // and the promise report it.
  "map-allocation-fails": () => {
    bufferFaults.map = () => globalThis.Promise.reject(new globalThis.RangeError("injected map allocation failure"));
  },
  "map-unlisted": () => {
    bufferFaults.map = () => globalThis.Promise.reject(new globalThis.DOMException("injected unlisted map refusal", "NotSupportedError"));
  },
  "map-invalid": () => {
    bufferFaults.map = function (original, mode) {
      return original.call(this, mode, this.size + 8);
    };
  },
  // Every map's outcome waits, after the host's, until `releaseMaps`.
  "maps-held": () => {
    holdMaps = true;
  },
  // The range a host refuses after the engine's checks passed, and a
  // throw the ledger does not list for it.
  "range-rejected": () => {
    bufferFaults.range = () => {
      throw new globalThis.DOMException("injected range refusal", "OperationError");
    };
  },
  "range-unlisted": () => {
    bufferFaults.range = () => {
      throw new globalThis.TypeError("injected unlisted range failure");
    };
  },
  // `writeBuffer` refuses its source as documented, or throws what the
  // ledger does not list.
  "write-rejected": () => {
    bufferFaults.write = () => {
      throw new globalThis.DOMException("injected write refusal", "OperationError");
    };
  },
  // External images (ledger §6): each host failure of the two calls, where
  // Chrome cannot be made to give it on demand, and what the ledger does
  // not list.
  "copy-unusable": () => {
    bufferFaults.copyExternal = () => {
      throw new globalThis.DOMException("injected unusable source", "InvalidStateError");
    };
  },
  "copy-tainted": () => {
    bufferFaults.copyExternal = () => {
      throw new globalThis.DOMException("injected tainted source", "SecurityError");
    };
  },
  "copy-unlisted": () => {
    bufferFaults.copyExternal = () => {
      throw new globalThis.TypeError("injected unlisted copy failure");
    };
  },
  "copy-spoofed": () => {
    bufferFaults.copyExternal = () => {
      throw { name: "SecurityError", message: "a plain object, not a DOMException" };
    };
  },
  "import-tainted": () => {
    bufferFaults.importExternal = () => {
      throw new globalThis.DOMException("injected tainted source", "SecurityError");
    };
  },
  "import-unusable": () => {
    bufferFaults.importExternal = () => {
      throw new globalThis.DOMException("injected unusable source", "InvalidStateError");
    };
  },
  "import-unlisted": () => {
    bufferFaults.importExternal = () => {
      throw new globalThis.DOMException("injected unlisted import failure", "OperationError");
    };
  },
  "import-spoofed": () => {
    bufferFaults.importExternal = () => {
      throw { name: "InvalidStateError", message: "a plain object, not a DOMException" };
    };
  },
  "write-unlisted": () => {
    bufferFaults.write = () => {
      throw new globalThis.TypeError("injected unlisted write failure");
    };
  },
  // The queue's completion promise rejects, which the ledger does not
  // document.
  "work-done-rejected": () => {
    bufferFaults.workDone = () => globalThis.Promise.reject(new globalThis.DOMException("injected completion failure", "AbortError"));
  },
  "no-api": () => globalThis.Object.defineProperty(globalThis.navigator, "gpu", { configurable: true, value: undefined }),
  insecure: () => globalThis.Object.defineProperty(globalThis, "isSecureContext", { configurable: true, value: false }),
  "adapter-null": (gpu) => wrap(gpu, "requestAdapter", () => globalThis.Promise.resolve(null)),
  // A rejection the ledger does not list for `requestAdapter`.
  "adapter-rejected": (gpu) => wrap(gpu, "requestAdapter", () => globalThis.Promise.reject(new globalThis.DOMException("injected adapter refusal", "AbortError"))),
  // The two documented device refusals, and three undocumented ones.
  "device-type-error": (gpu) => onAdapters(gpu, () => globalThis.Promise.reject(new globalThis.TypeError("injected feature refusal"))),
  "device-operation-error": (gpu) => onAdapters(gpu, () => globalThis.Promise.reject(new globalThis.DOMException("injected device refusal", "OperationError"))),
  "device-spoofed": (gpu) => onAdapters(gpu, () => globalThis.Promise.reject({ name: "OperationError", message: "a plain object, not a DOMException" })),
  "device-unlisted": (gpu) => onAdapters(gpu, () => globalThis.Promise.reject(new globalThis.DOMException("injected unlisted refusal", "NotSupportedError"))),
  // The device arrives already lost.
  "device-lost-at-birth": (gpu) =>
    onAdapters(gpu, function (original, ...args) {
      return original.apply(this, args).then((device) => {
        globalThis.Object.defineProperty(device, "lost", { configurable: true, value: globalThis.Promise.resolve(lostInfo("unknown", "injected loss at birth")) });
        return device;
      });
    }),
  // The next device's loss is the fixture's to settle, with `lose`.
  "lost-controlled": () => {
    controlLoss = true;
  },
  "pop-oom": () => {
    popFaults["out-of-memory"] = () => new globalThis.GPUOutOfMemoryError("injected out of memory");
  },
  "pop-internal": () => {
    popFaults.internal = () => new globalThis.GPUInternalError("injected internal error");
  },
  // A pop of the engine's own scopes that rejects: the ledger documents
  // none, so it is a defect.
  "pop-rejected": () => {
    popFaults.internal = () => globalThis.Promise.reject(new globalThis.DOMException("injected pop failure", "OperationError"));
  },
  // A validation scope that reports a plain object named like the error.
  "pop-spoofed": () => {
    popFaults.validation = () => ({ name: "GPUValidationError", message: "a plain object, not a GPUValidationError" });
  },
  "pops-held": () => {
    holdPops = true;
  },
  // A device's second push throws (a diagnostic session's own scopes), or
  // its fourth (the first scope a session pushes for its user).
  "push-throws-open": () => {
    pushThrowsAt = 2;
  },
  "push-throws-user": () => {
    pushThrowsAt = 4;
  },
  "create-throws": () => {
    createThrows = true;
  },
  // The device's `lost` settles with null, or the device has none: what the
  // engine reads of it throws, and that is a defect, never an unhandled
  // rejection.
  "device-null-lost-info": (gpu) =>
    onAdapters(gpu, function (original, ...args) {
      return original.apply(this, args).then((device) => {
        globalThis.Object.defineProperty(device, "lost", { configurable: true, value: globalThis.Promise.resolve(null) });
        return device;
      });
    }),
  "device-without-lost": (gpu) =>
    onAdapters(gpu, function (original, ...args) {
      return original.apply(this, args).then((device) => {
        globalThis.Object.defineProperty(device, "lost", { configurable: true, value: undefined });
        return device;
      });
    }),
  // Every later `requestAdapter` and `requestDevice` waits, after the host
  // answered, until `releaseRequest` settles it.
  "requests-held": () => {
    holdRequests = true;
  },
  // An adapter whose `maxBindGroups` is NaN: a snapshot read refuses it.
  "limits-nan": (gpu) =>
    wrap(gpu, "requestAdapter", function (original, ...args) {
      return original.apply(this, args).then((adapter) => {
        if (adapter === null) return adapter;
        const limits = {};
        for (const name in adapter.limits) limits[name] = adapter.limits[name];
        limits.maxBindGroups = globalThis.Number.NaN;
        globalThis.Object.defineProperty(adapter, "limits", { configurable: true, value: limits });
        return adapter;
      });
    }),
};

// What a hostile host throws where the ledger documents a `TypeError` of a
// format check (ledger §7): a plain object named like one, an `Error` named
// like one, and two native classes the ledger does not list there. Each is
// a defect, never `FormatFeatureRejected`.
const hostile = {
  plain: () => ({ name: "TypeError", message: "a plain object named TypeError" }),
  named: () => globalThis.Object.assign(new globalThis.Error("an Error named TypeError"), { name: "TypeError" }),
  range: () => new globalThis.RangeError("injected RangeError"),
  dom: () => new globalThis.DOMException("injected DOMException", "OperationError"),
};
for (const site of ["view", "render", "bundle"])
  for (const kind of globalThis.Object.keys(hostile))
    faults[`${site}-throws-${kind}`] = () => {
      bufferFaults[site] = () => {
        throw hostile[kind]();
      };
    };
faults["render-pipeline-range"] = () => {
  bufferFaults.renderAsync = () => globalThis.Promise.reject(new globalThis.RangeError("injected RangeError"));
};

// Every device: its scope stack as the page pushed it, so a pop knows its
// filter; its pops, held or faulted; its `createSampler`, counted or made
// to throw.
const instrument = (device) => {
  const stack = [];
  scopeStacks.set(device, stack);
  const count = (name) => {
    callCounts[name] = (callCounts[name] ?? 0) + 1;
  };
  // Every buffer the device makes: its map, its ranges.
  wrap(device, "createBuffer", function (original, descriptor) {
    count("createBuffer");
    if (descriptor?.mappedAtCreation === true && bufferFaults.createMapped !== undefined) return bufferFaults.createMapped();
    const buffer = original.call(this, descriptor);
    wrap(buffer, "mapAsync", function (map, ...args) {
      count("mapAsync");
      const fault = bufferFaults.map;
      const outcome = asked(fault === undefined ? map.apply(this, args) : fault.call(this, map, ...args));
      if (!holdMaps) return outcome;
      // Held, a rejection is handled here until it is released.
      outcome.then(null, () => null);
      return new globalThis.Promise((resolve, reject) => heldMaps.push({ outcome, resolve, reject }));
    });
    wrap(buffer, "getMappedRange", function (range, ...args) {
      count("getMappedRange");
      if (bufferFaults.range !== undefined) return bufferFaults.range();
      return range.apply(this, args);
    });
    return buffer;
  });
  wrap(device, "createTexture", function (original, ...args) {
    if (bufferFaults.texture !== undefined) return bufferFaults.texture();
    return original.apply(this, args);
  });
  wrap(device, "createComputePipelineAsync", function (original, ...args) {
    if (bufferFaults.pipeline !== undefined) return asked(bufferFaults.pipeline());
    return asked(original.apply(this, args));
  });
  wrap(device, "createShaderModule", function (original, ...args) {
    const module = original.apply(this, args);
    wrap(module, "getCompilationInfo", function (info) {
      return asked(bufferFaults.compilation === undefined ? info.call(this) : bufferFaults.compilation());
    });
    return module;
  });
  wrap(device, "createTexture", function (original, ...args) {
    const texture = original.apply(this, args);
    wrap(texture, "createView", function (view, ...rest) {
      if (bufferFaults.view !== undefined) return bufferFaults.view();
      return view.apply(this, rest);
    });
    return texture;
  });
  wrap(device, "createRenderPipeline", function (original, ...args) {
    if (bufferFaults.render !== undefined) return bufferFaults.render();
    return original.apply(this, args);
  });
  wrap(device, "createRenderPipelineAsync", function (original, ...args) {
    if (bufferFaults.renderAsync !== undefined) return asked(bufferFaults.renderAsync());
    return asked(original.apply(this, args));
  });
  // Immediates on a render pass or a bundle encoder: refused, or missing.
  const immediates = (encoder) => {
    if (bufferFaults.noImmediates === true) {
      globalThis.Object.defineProperty(encoder, "setImmediates", { configurable: true, value: undefined });
    } else if (typeof encoder.setImmediates === "function") {
      wrap(encoder, "setImmediates", function (set, ...data) {
        if (bufferFaults.immediates !== undefined) return bufferFaults.immediates();
        return set.apply(this, data);
      });
    }
    return encoder;
  };
  wrap(device, "createRenderBundleEncoder", function (original, ...args) {
    if (bufferFaults.bundle !== undefined) return bufferFaults.bundle();
    return immediates(original.apply(this, args));
  });
  wrap(device, "createCommandEncoder", function (original, ...args) {
    count("createCommandEncoder");
    const encoder = original.apply(this, args);
    wrap(encoder, "beginRenderPass", function (begin, ...rest) {
      return immediates(begin.apply(this, rest));
    });
    wrap(encoder, "beginComputePass", function (begin, ...rest) {
      const pass = begin.apply(this, rest);
      if (bufferFaults.noImmediates === true) globalThis.Object.defineProperty(pass, "setImmediates", { configurable: true, value: undefined });
      if (typeof pass.setImmediates === "function") {
        wrap(pass, "setImmediates", function (set, ...data) {
          if (bufferFaults.immediates !== undefined) return bufferFaults.immediates();
          return set.apply(this, data);
        });
      }
      return pass;
    });
    return encoder;
  });
  const queue = device.queue;
  wrap(queue, "writeBuffer", function (original, ...args) {
    count("writeBuffer");
    if (bufferFaults.write !== undefined) return bufferFaults.write();
    return original.apply(this, args);
  });
  wrap(queue, "copyExternalImageToTexture", function (original, ...args) {
    count("copyExternalImageToTexture");
    if (bufferFaults.copyExternal !== undefined) return bufferFaults.copyExternal();
    return original.apply(this, args);
  });
  wrap(device, "importExternalTexture", function (original, ...args) {
    count("importExternalTexture");
    if (bufferFaults.importExternal !== undefined) return bufferFaults.importExternal();
    return original.apply(this, args);
  });
  wrap(queue, "submit", function (original, ...args) {
    count("submit");
    return original.apply(this, args);
  });
  wrap(queue, "onSubmittedWorkDone", function (original, ...args) {
    return asked(bufferFaults.workDone === undefined ? original.apply(this, args) : bufferFaults.workDone());
  });
  let pushes = 0;
  wrap(device, "pushErrorScope", function (original, filter) {
    pushes += 1;
    if (pushes === pushThrowsAt) throw new globalThis.TypeError(`injected failure of push ${pushes}`);
    stack.push(filter);
    return original.call(this, filter);
  });
  wrap(device, "popErrorScope", function (original) {
    const filter = stack.pop();
    const fault = popFaults[filter];
    const native = asked(original.call(this));
    if (!holdPops) return answer(native, fault);
    // A held pop's fault is applied only when it is released, so no
    // rejected promise waits unhandled in the stub while it is held.
    return new globalThis.Promise((resolve, reject) => held.push({ filter, native, fault, resolve, reject }));
  });
  wrap(device, "createSampler", function (original, ...args) {
    callCounts.createSampler = (callCounts.createSampler ?? 0) + 1;
    if (createThrows) {
      globalThis.queueMicrotask(() => globalThis.console.log(`error scopes left open after the throw: ${stack.length}`));
      throw new globalThis.RangeError("injected createSampler failure");
    }
    return original.apply(this, args);
  });
};

// Every `webgpu` context the page gets, on either host: null while
// "context-null" holds, and its `configure` and `getCurrentTexture`
// faulted while "configure-type-error" or "current-unlisted" hold.
let contextNull = false;
const instrumentedContexts = new globalThis.WeakSet();
const instrumentContext = (context) => {
  if (context === null || instrumentedContexts.has(context)) return context;
  instrumentedContexts.add(context);
  wrap(context, "configure", function (original, ...args) {
    if (bufferFaults.configure !== undefined) return bufferFaults.configure();
    return original.apply(this, args);
  });
  wrap(context, "getCurrentTexture", function (original, ...args) {
    if (bufferFaults.current !== undefined) return bufferFaults.current();
    return original.apply(this, args);
  });
  return context;
};
let contextsWrapped = false;
const wrapContexts = () => {
  if (contextsWrapped) return;
  contextsWrapped = true;
  for (const owner of [globalThis.HTMLCanvasElement, globalThis.OffscreenCanvas]) {
    if (owner === undefined || typeof owner.prototype.getContext !== "function") continue;
    wrap(owner.prototype, "getContext", function (original, kind, ...rest) {
      if (kind !== "webgpu") return original.call(this, kind, ...rest);
      if (contextNull) return null;
      return instrumentContext(original.call(this, kind, ...rest));
    });
  }
};

// A flag a microtask sets, for a fixture to see that no microtask ran
// between two points of one synchronous callback.
let microtaskRan = true;
export const armMicrotask = (_unit) => {
  microtaskRan = false;
  globalThis.queueMicrotask(() => {
    microtaskRan = true;
  });
  return null;
};
export const microtaskHasRun = (_unit) => microtaskRan;

let host = null;
let hostRequestAdapter = null;
// The page's own `isSecureContext`, as the host defined it, before any fault.
let secureContext = null;

// The host of this page as no fault has touched it: the fake's
// `navigator.gpu`, made once, or the native one; the secure context the
// page has; and every device's `lost` replaced while "lost-controlled"
// holds. Each `inject` starts from it, so faults never pile up.
function prepare() {
  renderLog.length = 0;
  raisedFlags.clear();
  contextNull = false;
  if (!native()) fakeCanvases();
  if (!native()) fakeMedia();
  wrapContexts();
  controlLoss = false;
  popFaults = {};
  holdPops = false;
  pushThrowsAt = 0;
  createThrows = false;
  moreFeatures = false;
  holdRequests = false;
  bufferFaults = {};
  holdMaps = false;
  if (native()) {
    delete globalThis.navigator.gpu;
    if (secureContext === null) secureContext = globalThis.Object.getOwnPropertyDescriptor(globalThis, "isSecureContext") ?? false;
    if (secureContext === false) delete globalThis.isSecureContext;
    else globalThis.Object.defineProperty(globalThis, "isSecureContext", secureContext);
  } else {
    globalThis.Object.defineProperty(globalThis, "isSecureContext", { configurable: true, value: true });
    globalThis.Object.defineProperty(globalThis, "GPUValidationError", { configurable: true, value: FakeValidationError });
    globalThis.Object.defineProperty(globalThis, "GPUOutOfMemoryError", { configurable: true, value: FakeOutOfMemoryError });
    globalThis.Object.defineProperty(globalThis, "GPUInternalError", { configurable: true, value: FakeInternalError });
    globalThis.Object.defineProperty(globalThis, "GPUPipelineError", { configurable: true, value: FakePipelineError });
  }
  if (host !== null) {
    if (!native()) globalThis.Object.defineProperty(globalThis.navigator, "gpu", { configurable: true, value: host });
    host.requestAdapter = hostRequestAdapter;
    return host;
  }
  if (!native()) globalThis.Object.defineProperty(globalThis.navigator, "gpu", { configurable: true, value: fakeGpu() });
  host = globalThis.navigator.gpu;
  // Next to the host: the host answers, and a held request waits after it
  // for `releaseRequest`; the loss control and every fault see it after.
  const hostRequest = host.requestAdapter;
  host.requestAdapter = function (...args) {
    return holding(() => hostRequest.apply(this, args)).then((adapter) => {
      if (adapter !== null) wrap(adapter, "requestDevice", function (request, ...rest) {
        return holding(() => request.apply(this, rest));
      });
      return adapter;
    });
  };
  onAdapters(host, function (original, ...args) {
    return original.apply(this, args).then((device) => {
      instrument(device);
      // A destroyed device's loss is an answer `later` waits for.
      wrap(device, "destroy", function (destroy) {
        if (!controlledDevices.has(this)) asked(this.lost);
        return destroy.call(this);
      });
      if (controlLoss) {
        controlLoss = false;
        controlledDevices.add(device);
        const entry = {};
        const lost = new globalThis.Promise((done, fail) => {
          entry.resolve = done;
          entry.reject = fail;
        });
        globalThis.Object.defineProperty(device, "lost", { configurable: true, value: lost });
        controlled.push(entry);
      }
      return device;
    });
  }, false);
  hostRequestAdapter = host.requestAdapter;
  return host;
}

export const inject = (scenarios) => {
  const gpu = prepare();
  for (const scenario of scenarios.split(",")) {
    const fault = faults[scenario];
    if (fault === undefined) throw new globalThis.Error(`GpuHost.inject: no scenario "${scenario}"`);
    fault(gpu);
  }
  return null;
};

// A pop's answer: the host's, or the fault's once the host has answered.
const answer = (native, fault) => (fault === undefined ? native : native.then(() => fault()));
const settle = (entry) => answer(entry.native, entry.fault).then(entry.resolve, entry.reject);

// Every held pop, the latest first, each settled as its host pop did.
export const releasePops = (_unit) => {
  let chain = globalThis.Promise.resolve();
  for (const entry of held.splice(0).reverse()) chain = chain.then(() => settle(entry));
  return null;
};

export const calls = (name) => callCounts[name] ?? 0;

export const lose = (reason) => {
  const entry = controlled[controlled.length - 1];
  if (entry === undefined) throw new globalThis.Error("GpuHost.lose: no device was made under \"lost-controlled\"");
  if (reason === "reject") entry.reject(new globalThis.DOMException("injected rejection of lost", "AbortError"));
  else entry.resolve(lostInfo(reason, "injected loss"));
  return null;
};

// Settle the latest held request: `"host"` as the host did, or rejected
// with an `OperationError` (`"reject-operation"`) or a `DOMException` the
// ledger does not list (`"reject-unlisted"`).
export const releaseRequest = (how) => {
  const entry = heldRequests.pop();
  if (entry === undefined) throw new globalThis.Error("GpuHost.releaseRequest: no request is held");
  if (how === "host") asked(entry.call()).then(entry.resolve, entry.reject);
  else if (how === "reject-operation") entry.reject(new globalThis.DOMException("injected device refusal", "OperationError"));
  else if (how === "reject-unlisted") entry.reject(new globalThis.DOMException("injected unlisted refusal", "NotSupportedError"));
  else throw new globalThis.Error(`GpuHost.releaseRequest: no way "${how}"`);
  return null;
};

// Call `f` once every request the host was asked has been answered and
// 64 more microtasks have run: by then each reaction an answer set off has
// run, the engine's included.
export const later = (f) => {
  let chain = globalThis.Promise.allSettled(hostAnswers.slice());
  for (let i = 0; i < 64; i += 1) chain = chain.then(() => null);
  chain.then(() => f(null));
  return null;
};

// The latest held pop of `filter` alone, settled as its host pop did.
export const releasePop = (filter) => {
  const at = held.findLastIndex((entry) => entry.filter === filter);
  if (at < 0) throw new globalThis.Error(`GpuHost.releasePop: no "${filter}" pop is held`);
  settle(held.splice(at, 1)[0]);
  return null;
};

// Every held map, in the order they were asked, each settled as its
// host map did.
export const releaseMaps = (_unit) => {
  for (const settle of heldFakeMaps.splice(0)) settle();
  for (const entry of heldMaps.splice(0)) entry.outcome.then(entry.resolve, entry.reject);
  return null;
};

// Storage a host can make and `Binary` never does (#1268): a resizable
// `ArrayBuffer`, and a growable `SharedArrayBuffer` where the page has
// shared memory. Neither ever resizes here.
export const resizable = (bytes) => new globalThis.ArrayBuffer(bytes, { maxByteLength: bytes * 2 });
export const sharedMemory = (_unit) => globalThis.SharedArrayBuffer !== undefined;
export const growable = (bytes) => new globalThis.SharedArrayBuffer(bytes, { maxByteLength: bytes * 2 });
export const resizableBytes = (bytes) => new globalThis.Uint8Array(resizable(bytes));
export const growableBytes = (bytes) => new globalThis.Uint8Array(growable(bytes));
export const resizableWords = (count) => new globalThis.Uint32Array(resizable(count * 4));

const noted = [];
export const note = (line) => {
  noted.push(line);
  return null;
};
export const notes = (_unit) => noted.splice(0);

let keptBuffer = null;
export const keep = (buffer) => {
  keptBuffer = buffer;
  return null;
};
export const kept = (_unit) => keptBuffer;

// The render commands issued since the last call, oldest first.
export const commands = (_unit) => renderLog.splice(0);

let keptBatchValue = null;
export const keepBatch = (batch) => {
  keptBatchValue = batch;
  return null;
};
export const keptBatch = (_unit) => keptBatchValue;


// A native call the engine never makes: a sampler the device refuses, made
// outside every error scope, so its validation error is uncaptured.
export const escape = (device) => {
  device.createSampler({ lodMinClamp: 10, lodMaxClamp: 1 });
  // An answer of the GPU process after the error, for the page to wait on.
  device.queue.onSubmittedWorkDone();
  return null;
};

// An `uncapturederror` event whose error is a plain object named like a GPU
// error, dispatched on the device.
export const escapeSpoofed = (device) => {
  const event = new globalThis.Event("uncapturederror");
  globalThis.Object.defineProperty(event, "error", { value: { name: "GPUValidationError", message: "a plain object, not a GPUValidationError" } });
  device.dispatchEvent(event);
  return null;
};

// Every instrumented device's error scope stack, as the page pushed it.
const scopeStacks = new globalThis.WeakMap();

// Log how many error scopes of the device are open three tasks later:
// after a throw, once the runtime's teardown (a task after the throw) ran
// the finalisers of every fiber.
export const logScopesLater = (device) => {
  const log = () => globalThis.console.log(`error scopes open: ${(scopeStacks.get(device) ?? []).length}`);
  globalThis.setTimeout(() => globalThis.setTimeout(() => globalThis.setTimeout(log, 0), 0), 0);
  return null;
};

// Throw a native `TypeError`, as application code might.
export const fail = (message) => {
  throw new globalThis.TypeError(message);
};

// How many error scopes of the device are open now, as the page pushed them.
export const openScopes = (device) => (scopeStacks.get(device) ?? []).length;

// Write `line` to the console, where a page that stops still shows it.
export const log = (line) => {
  globalThis.console.log(line);
  return null;
};

// Named flags a page raises and reads, cleared by each `inject`: what lets
// one fiber wait for another without joining it.
const raisedFlags = new globalThis.Set();
export const raise = (name) => {
  raisedFlags.add(name);
  return null;
};
export const raised = (name) => raisedFlags.has(name);

// ---- Media sources (docs/design/webgpu.md §8; ledger §6) -------------------
//
// The image and video elements the external-image fixtures copy and import,
// made from the opaque RGBA pixels a fixture gives. In Chrome an image is
// the driver's `/_media/image.bmp`, a BMP of those pixels, from the page's
// origin or from another one (`localhost`, which taints it); a video plays a
// stream captured from a canvas holding them. On the fake host neither
// loads: an element is given the state the fixture asks for, and the fake's
// copy reads its size from it. Where the page lacks them (happy-dom), a
// fake `VideoFrame`, `ImageBitmap`, `createImageBitmap` and `ImageData`
// keep the shapes `Browser.Image` and `Browser.Video` read.
// Sources the fake host treats as tainted by another origin.
const taintedMedia = new globalThis.WeakSet();
const mediaSize = (image) => {
  if (image instanceof globalThis.HTMLImageElement) return { width: image.naturalWidth, height: image.naturalHeight };
  if (image instanceof globalThis.HTMLVideoElement) return { width: image.videoWidth, height: image.videoHeight };
  if (image.displayWidth !== undefined) return { width: image.displayWidth, height: image.displayHeight };
  return { width: image.width, height: image.height };
};
const closedMedia = (image) => image.codedWidth === 0 || (image.close !== undefined && image.width === 0);

// A load in real time holds the driver's settle of a step, as a pending
// native WebGPU promise does (its count of them), from the moment the load
// starts until `releaseMedia`, which `GpuPage` calls once the scenario that
// asked for the element has returned its lines: so the step's transcript
// is taken after the scenario's output, never between the load and it.
const mediaHolds = [];
const awaited = () => {
  const record = globalThis.__beniHarness?.gpu;
  if (record === undefined) return;
  record.pending += 1;
  mediaHolds.push(() => {
    record.pending -= 1;
  });
};
export const releaseMedia = (_unit) => {
  for (const release of mediaHolds.splice(0)) release();
  return null;
};

let mediaCount = 0;
const hex = (pixels) => globalThis.Array.from(new globalThis.Uint8Array(pixels), (b) => b.toString(16).padStart(2, "0")).join("");
// The driver's BMP of `pixels`, `width` wide, from `origin`.
const mediaUrl = (origin, pixels, width) => {
  mediaCount += 1;
  return `${origin}/_media/image.bmp?w=${width}&px=${hex(pixels)}&n=${mediaCount}`;
};

export const image = (kind, pixels, width, done) => {
  const element = new globalThis.Image();
  const height = pixels.byteLength / 4 / width;
  if (kind === "empty") return void globalThis.queueMicrotask(() => done(element));
  if (!native()) {
    const states = {
      same: { complete: true, currentSrc: "fake:image", naturalWidth: width, naturalHeight: height },
      cross: { complete: true, currentSrc: "fake:cross", naturalWidth: width, naturalHeight: height },
      broken: { complete: true, currentSrc: "fake:broken", naturalWidth: 0, naturalHeight: 0 },
      loading: { complete: false, currentSrc: "fake:loading", naturalWidth: 0, naturalHeight: 0 },
      reloading: { complete: false, currentSrc: "fake:image", naturalWidth: width, naturalHeight: height },
    };
    const state = states[kind];
    if (state === undefined) throw new globalThis.Error(`GpuHost.image: no kind "${kind}"`);
    for (const [name, value] of globalThis.Object.entries(state)) globalThis.Object.defineProperty(element, name, { configurable: true, value });
    if (kind === "cross") taintedMedia.add(element);
    return void globalThis.queueMicrotask(() => done(element));
  }
  const here = globalThis.location.origin;
  const there = `http://localhost:${globalThis.location.port}`;
  if (kind === "same") element.src = mediaUrl(here, pixels, width);
  else if (kind === "cross") element.src = mediaUrl(there, pixels, width);
  else if (kind === "broken") element.src = `${here}/_media/missing.bmp?n=${(mediaCount += 1)}`;
  else if (kind === "reloading") {
    // Loaded, then given a new source the driver holds back: its current
    // request is the loaded image while the new one is pending.
    awaited();
    element.onload = () => {
      element.onload = null;
      element.src = `${mediaUrl(here, pixels, width)}&delay=5000`;
      globalThis.queueMicrotask(() => done(element));
    };
    element.src = mediaUrl(here, pixels, width);
    return;
  } else if (kind === "loading") {
    // The driver holds this one back, so it is still loading when used.
    element.src = `${mediaUrl(here, pixels, width)}&delay=5000`;
    return void globalThis.queueMicrotask(() => done(element));
  } else throw new globalThis.Error(`GpuHost.image: no kind "${kind}"`);
  awaited();
  element.onload = () => done(element);
  element.onerror = () => done(element);
};

export const video = (kind, pixels, width, done) => {
  const element = globalThis.document.createElement("video");
  const height = pixels.byteLength / 4 / width;
  if (kind === "empty") return void globalThis.queueMicrotask(() => done(element));
  if (kind !== "ready") throw new globalThis.Error(`GpuHost.video: no kind "${kind}"`);
  if (!native()) {
    for (const [name, value] of globalThis.Object.entries({ readyState: 4, videoWidth: width, videoHeight: height }))
      globalThis.Object.defineProperty(element, name, { configurable: true, value });
    return void globalThis.queueMicrotask(() => done(element));
  }
  const canvas = globalThis.document.createElement("canvas");
  canvas.width = width;
  canvas.height = height;
  const context = canvas.getContext("2d");
  const paint = () => context.putImageData(new globalThis.ImageData(new globalThis.Uint8ClampedArray(pixels.slice(0)), width, height), 0, 0);
  paint();
  // A captured canvas sends a frame when it is painted. The page's timers
  // run on the driver's virtual clock, so each frame the element presents
  // paints the next one.
  element.muted = true;
  element.srcObject = canvas.captureStream();
  paint();
  awaited();
  // Ready once three frames of the image's size were presented: a decoded
  // frame of the stream, not the element's first, which can still be blank.
  let presented = 0;
  const shown = () => {
    if (element.readyState >= 2 && element.videoWidth === width && element.videoHeight === height) presented += 1;
    if (presented >= 3) done(element);
    else {
      paint();
      element.requestVideoFrameCallback(shown);
    }
  };
  element.requestVideoFrameCallback(shown);
  element.play();
};

// Fakes of the media classes happy-dom lacks or keeps apart from its own
// constructors, for the fake host only.
function FakeImageData(data, width, height, settings) {
  this.data = data;
  this.width = width;
  this.height = height ?? data.length / 4 / width;
  this.colorSpace = settings?.colorSpace ?? "srgb";
  this.pixelFormat = settings?.pixelFormat ?? "rgba-unorm8";
}
function FakeImageBitmap(width, height) {
  this.width = width;
  this.height = height;
}
FakeImageBitmap.prototype.close = function () {
  this.width = 0;
  this.height = 0;
};
function FakeVideoFrame(source, init) {
  const size = mediaSize(source);
  if (size.width === 0) throw new globalThis.DOMException("the source is closed", "InvalidStateError");
  this.codedWidth = size.width;
  this.codedHeight = size.height;
  this.displayWidth = size.width;
  this.displayHeight = size.height;
  this.timestamp = init?.timestamp ?? source.timestamp ?? 0;
  this.duration = init?.duration ?? null;
  this.rotation = init?.rotation ?? 0;
  this.flip = init?.flip ?? false;
  this.format = "RGBA";
}
FakeVideoFrame.prototype.close = function () {
  this.codedWidth = 0;
  this.codedHeight = 0;
  this.displayWidth = 0;
  this.displayHeight = 0;
  this.format = null;
};
FakeVideoFrame.prototype.clone = function () {
  if (this.codedWidth === 0) throw new globalThis.DOMException("the frame is closed", "InvalidStateError");
  return new FakeVideoFrame(this, { timestamp: this.timestamp });
};
let mediaFaked = false;
const fakeMedia = () => {
  if (mediaFaked) return;
  mediaFaked = true;
  globalThis.ImageData = FakeImageData;
  globalThis.ImageBitmap = FakeImageBitmap;
  globalThis.VideoFrame = FakeVideoFrame;
  globalThis.createImageBitmap = (source, ...rest) => {
    const size = mediaSize(source);
    if (size.width === 0 || size.height === 0) return globalThis.Promise.reject(new globalThis.DOMException("the source has no pixels", "InvalidStateError"));
    const crop = rest.length >= 4 ? { width: globalThis.Math.abs(rest[2]), height: globalThis.Math.abs(rest[3]) } : size;
    return globalThis.Promise.resolve(new FakeImageBitmap(crop.width, crop.height));
  };
};

// Log what `probe` answers three tasks later, as `logScopesLater` does:
// after a throw, what the runtime's teardown left.
export const logLater = (label, probe) => {
  const log = () => globalThis.console.log(`${label}: ${probe(null)}`);
  globalThis.setTimeout(() => globalThis.setTimeout(() => globalThis.setTimeout(log, 0), 0), 0);
  return null;
};

// Whether two handles are the same native object.
export const sameObject = (first, second) => first === second;
