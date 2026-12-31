// The native half of the WebGPU differential harness (docs/design/webgpu.md
// §10): the operation sequence `GpuDiff.beni` generates, run on raw WebGPU —
// whichever host `GpuHost.inject` prepared — on a device of its own, with
// each operation's outcome observed the way a JavaScript program observes
// it: an exception the specification throws, a rejected promise, or an
// error one of the operation's own error scopes caught. Nothing here knows
// beni's rules; the beni half runs the same text through the wrappers and
// the two outcome lists are compared.

// GPUMapMode.READ.
const MAP_READ = 1;

const pattern = (op, length) => {
  const bytes = new globalThis.Uint8Array(length);
  for (let i = 0; i < length; i += 1) bytes[i] = (op * 37 + i * 11 + 5) % 256;
  return bytes;
};

const hex = (bytes) => globalThis.Array.from(bytes, (b) => b.toString(16).padStart(2, "0")).join("");

// The exceptions the specification names for these operations, and only
// those: anything else is a fault of the harness or the host and is
// re-thrown.
const expected = (e) =>
  e instanceof globalThis.RangeError ||
  (e instanceof globalThis.DOMException && (e.name === "OperationError" || e.name === "AbortError"));

// Run `body` between a validation and an out-of-memory scope. Its outcome
// is "error" when it threw an expected exception, its promise rejected
// with one, or a scope caught an error, and otherwise the token it gave
// ("ok" when it gave none).
const scoped = (device, body) => {
  device.pushErrorScope("validation");
  device.pushErrorScope("out-of-memory");
  let outcome;
  try {
    outcome = globalThis.Promise.resolve(body()).then(
      (token) => token ?? "ok",
      (e) => {
        if (!expected(e)) throw e;
        return "error";
      },
    );
  } catch (e) {
    if (!expected(e)) throw e;
    outcome = globalThis.Promise.resolve("error");
  }
  const memory = device.popErrorScope();
  const validation = device.popErrorScope();
  return globalThis.Promise.all([outcome, memory, validation]).then(([token, m, v]) => (m !== null || v !== null ? "error" : token));
};

// Encode `encode`'s commands in one encoder and submit them, between scopes.
const encoded = (device, encode) =>
  scoped(device, () => {
    const encoder = device.createCommandEncoder();
    encode(encoder);
    device.queue.submit([encoder.finish()]);
  });

// ---- Textures ----

// The bytes of one texel of each format the generator names.
const texelBytes = { rgba8unorm: 4, "rgba8unorm-srgb": 4, r32uint: 4, r8uint: 1, rg8unorm: 2 };
const COPY_DST = 8;

// A descriptor's optional member: left out for `-1` and `-`.
const given = (entries) => globalThis.Object.fromEntries(entries.filter(([, value]) => value !== -1 && value !== "-"));
const origin = ([x, y, z]) => ({ x, y, z });
const extent = ([width, height, depthOrArrayLayers]) => ({ width, height, depthOrArrayLayers });
const layoutOf = ([offset, bytesPerRow, rowsPerImage]) => given([["offset", offset], ["bytesPerRow", bytesPerRow], ["rowsPerImage", rowsPerImage]]);

// A whole mip level, copied into a buffer of its own and read back with
// its rows packed.
const texels = (device, texture, mipLevel) => {
  const half = (size) => globalThis.Math.max(1, size >> mipLevel);
  const width = half(texture.width);
  const height = half(texture.height);
  const layers = texture.dimension === "3d" ? half(texture.depthOrArrayLayers) : texture.depthOrArrayLayers;
  let buffer = null;
  return scoped(device, () => {
    buffer = device.createBuffer({ size: 256 * height * layers, usage: MAP_READ | COPY_DST });
    const encoder = device.createCommandEncoder();
    encoder.copyTextureToBuffer({ texture, mipLevel }, { buffer, bytesPerRow: 256, rowsPerImage: height }, [width, height, layers]);
    device.queue.submit([encoder.finish()]);
    return buffer.mapAsync(MAP_READ).then(() => {
      const bytes = new globalThis.Uint8Array(buffer.getMappedRange());
      const length = width * texelBytes[texture.format];
      let out = "bytes:";
      for (let row = 0; row < height * layers; row += 1) out += hex(bytes.subarray(row * 256, row * 256 + length));
      return out;
    });
  }).then((token) => {
    buffer?.destroy();
    return token;
  });
};

const textureKinds = ["texture", "wreck", "upload", "b2t", "t2b", "t2t", "view", "texels"];
const textureStep = (device, { slots, textures }, i, kind, f, n) => {
  if (kind === "texture") {
    const [k, width, height, depthOrArrayLayers, mipLevelCount, sampleCount] = n;
    const viewFormats = f[9] === "-" ? [] : [f[9]];
    textures[k] = null;
    return scoped(device, () => {
      textures[k] = device.createTexture({ size: { width, height, depthOrArrayLayers }, mipLevelCount, sampleCount, dimension: f[6], format: f[7], usage: n[8], viewFormats });
    });
  }
  const texture = textures[n[0]];
  if (kind === "wreck") {
    texture?.destroy();
    return globalThis.Promise.resolve("ok");
  }
  if (texture === null) return globalThis.Promise.resolve("error");
  const side = { texture, mipLevel: n[1], origin: origin(n.slice(2, 5)) };
  const size = extent(n.slice(5, 8));
  if (kind === "upload") return scoped(device, () => device.queue.writeTexture(side, pattern(i, n[11]), layoutOf(n.slice(8, 11)), size));
  if (kind === "b2t" || kind === "t2b") {
    const buffer = slots[n[11]];
    if (buffer === null) return globalThis.Promise.resolve("error");
    const linear = { buffer, ...layoutOf(n.slice(8, 11)) };
    return encoded(device, (encoder) => (kind === "b2t" ? encoder.copyBufferToTexture(linear, side, size) : encoder.copyTextureToBuffer(side, linear, size)));
  }
  if (kind === "t2t") {
    // Into the destination's layer or slice `z`, at the source's x and y.
    const [, b, mipLevel, mipB, z] = n;
    const target = textures[b];
    if (target === null) return globalThis.Promise.resolve("error");
    const at = n.slice(5, 8);
    return encoded(device, (encoder) =>
      encoder.copyTextureToTexture({ texture, mipLevel, origin: origin(at) }, { texture: target, mipLevel: mipB, origin: origin([at[0], at[1], z]) }, extent(n.slice(8, 11))),
    );
  }
  if (kind === "view") {
    const [, , , baseMipLevel, mipLevelCount, baseArrayLayer, arrayLayerCount] = n;
    const shape = given([["dimension", f[1]], ["format", f[2]], ["mipLevelCount", mipLevelCount], ["arrayLayerCount", arrayLayerCount]]);
    return scoped(device, () => {
      texture.createView({ ...shape, baseMipLevel, baseArrayLayer });
    });
  }
  if (kind === "texels") return texels(device, texture, n[1]);
  return null;
};

// ---- Compute and query sets ----

const VISIBLE_IN_COMPUTE = 4;
const RENDER_ATTACHMENT = 16;

// A whole buffer, copied into a mappable one and read back.
const fetched = (device, source) => {
  let buffer = null;
  return scoped(device, () => {
    buffer = device.createBuffer({ size: source.size, usage: MAP_READ | COPY_DST });
    const encoder = device.createCommandEncoder();
    encoder.copyBufferToBuffer(source, 0, buffer, 0, source.size);
    device.queue.submit([encoder.finish()]);
    return buffer.mapAsync(MAP_READ).then(() => "bytes:" + hex(new globalThis.Uint8Array(buffer.getMappedRange())));
  }).then((token) => {
    buffer?.destroy();
    return token;
  });
};

const firstBinding = { affine: "read-only-storage", scale: "uniform", swap: "storage" };
const computeKinds = ["args", "fetch", "compute", "queries", "unquery", "occlude", "resolve"];
const computeStep = (device, { slots, queries, kernel }, kind, f, n) => {
  if (kind === "queries") {
    queries[n[0]] = null;
    return scoped(device, () => {
      queries[n[0]] = device.createQuerySet({ type: "occlusion", count: n[1] });
    });
  }
  if (kind === "compute") {
    const [, a, offsetA, sizeA, b, offsetB, sizeB, dynamic, indirect, x, y, z] = n;
    if (slots[a] === null || slots[b] === null || (indirect !== -1 && slots[indirect] === null)) return globalThis.Promise.resolve("error");
    return scoped(device, () => {
      const module = device.createShaderModule({ code: kernel(f[0]) });
      const entry = (binding, type, size) => ({ binding, visibility: VISIBLE_IN_COMPUTE, buffer: { type, hasDynamicOffset: binding === 1, minBindingSize: globalThis.Math.max(0, size) } });
      const explicit = dynamic < 0 ? null : device.createBindGroupLayout({ entries: [entry(0, firstBinding[f[0]], sizeA), entry(1, "storage", sizeB)] });
      const pipeline = device.createComputePipeline({ layout: explicit === null ? "auto" : device.createPipelineLayout({ bindGroupLayouts: [explicit] }), compute: { module } });
      const resource = (buffer, offset, size) => ({ buffer, offset, ...given([["size", size]]) });
      const group = device.createBindGroup({
        layout: explicit ?? pipeline.getBindGroupLayout(0),
        entries: [{ binding: 0, resource: resource(slots[a], offsetA, sizeA) }, { binding: 1, resource: resource(slots[b], offsetB, sizeB) }],
      });
      const encoder = device.createCommandEncoder();
      const pass = encoder.beginComputePass();
      pass.setPipeline(pipeline);
      if (dynamic !== -2) pass.setBindGroup(0, group, dynamic < 0 ? [] : [dynamic]);
      if (indirect === -1) pass.dispatchWorkgroups(x, y, z);
      else pass.dispatchWorkgroupsIndirect(slots[indirect], x);
      pass.end();
      device.queue.submit([encoder.finish()]);
    });
  }
  if (kind === "args" || kind === "fetch") {
    const buffer = slots[n[0]];
    if (buffer === null) return globalThis.Promise.resolve("error");
    return kind === "fetch" ? fetched(device, buffer) : scoped(device, () => device.queue.writeBuffer(buffer, n[1], new globalThis.Uint32Array(n.slice(2, 5))));
  }
  const set = queries[n[0]];
  if (kind === "unquery") {
    set?.destroy();
    return globalThis.Promise.resolve("ok");
  }
  if (set === null) return globalThis.Promise.resolve("error");
  if (kind === "occlude") {
    const target = device.createTexture({ size: [4, 4], format: "rgba8unorm", usage: RENDER_ATTACHMENT });
    return encoded(device, (encoder) => {
      const pass = encoder.beginRenderPass({ colorAttachments: [{ view: target.createView(), loadOp: "clear", storeOp: "store" }], occlusionQuerySet: set });
      for (const index of n.slice(1, 3)) {
        pass.beginOcclusionQuery(index);
        pass.endOcclusionQuery();
      }
      pass.end();
    }).then((token) => {
      target.destroy();
      return token;
    });
  }
  // resolve
  const buffer = slots[n[3]];
  if (buffer === null) return globalThis.Promise.resolve("error");
  return encoded(device, (encoder) => encoder.resolveQuerySet(set, n[1], n[2], buffer, n[4]));
};

const step = (device, state, i, text) => {
  const { slots } = state;
  const [kind, ...rest] = text.split(" ");
  const n = rest.map(globalThis.Number);
  const other = textureKinds.includes(kind) ? textureStep(device, state, i, kind, rest, n) : null;
  if (other !== null) return other;
  if (computeKinds.includes(kind)) return computeStep(device, state, kind, rest, n);
  if (kind === "create") {
    const [k, size, usage, atCreation] = n;
    slots[k] = null;
    // An invalid buffer stays in its slot, as the native API keeps it.
    return scoped(device, () => {
      const buffer = device.createBuffer({ size, usage, mappedAtCreation: atCreation === 1 });
      slots[k] = buffer;
      if (atCreation === 1) {
        new globalThis.Uint8Array(buffer.getMappedRange()).set(pattern(i, size));
        buffer.unmap();
      }
    });
  }
  if (kind === "destroy") {
    slots[n[0]]?.destroy();
    return globalThis.Promise.resolve("ok");
  }
  const buffer = slots[n[0]];
  if (buffer === null) return globalThis.Promise.resolve("error");
  if (kind === "write") return scoped(device, () => device.queue.writeBuffer(buffer, n[1], pattern(i, n[2])));
  if (kind === "copy") {
    const target = slots[n[1]];
    if (target === null) return globalThis.Promise.resolve("error");
    return scoped(device, () => {
      const encoder = device.createCommandEncoder();
      encoder.copyBufferToBuffer(buffer, n[2], target, n[3], n[4]);
      device.queue.submit([encoder.finish()]);
    });
  }
  if (kind === "late") {
    // A copy encoded while both buffers live, its source destroyed before
    // the submit.
    const target = slots[n[1]];
    if (target === null) return globalThis.Promise.resolve("error");
    return scoped(device, () => {
      const encoder = device.createCommandEncoder();
      encoder.copyBufferToBuffer(buffer, n[2], target, n[3], n[4]);
      const commands = encoder.finish();
      buffer.destroy();
      device.queue.submit([commands]);
    });
  }
  if (kind === "clear")
    return scoped(device, () => {
      const encoder = device.createCommandEncoder();
      encoder.clearBuffer(buffer, n[1], n[2]);
      device.queue.submit([encoder.finish()]);
    });
  if (kind === "read")
    return scoped(device, () =>
      buffer.mapAsync(MAP_READ).then(() => {
        const bytes = "bytes:" + hex(new globalThis.Uint8Array(buffer.getMappedRange()));
        buffer.unmap();
        return bytes;
      }),
    ).then((token) => {
      buffer.unmap();
      return token;
    });
  if (kind === "map")
    return scoped(device, () => buffer.mapAsync(MAP_READ, n[1], n[2])).then((token) => {
      buffer.unmap();
      return token;
    });
  throw new globalThis.Error(`GpuDiff: no operation "${kind}"`);
};

// Run `text` natively, `kernel` giving a shader's WGSL by its name, and call `done` with the outcomes, one token per
// operation. A fault of the harness itself is reported as its outcome, so
// the comparison fails and names it.
export const runNative = (text, kernel, done) => {
  const ops = text === "" ? [] : text.split(";");
  const state = { slots: [null, null, null, null, null, null], textures: [null, null, null], queries: [null, null, null], kernel };
  const out = [];
  let device = null;
  let chain = globalThis.navigator.gpu
    .requestAdapter()
    .then((adapter) => adapter.requestDevice())
    .then((d) => {
      device = d;
    });
  ops.forEach((op, i) => {
    chain = chain.then(() => step(device, state, i, op)).then((token) => {
      out.push(token);
    });
  });
  chain.then(
    () => {
      device.destroy();
      done(out.join(" "));
    },
    (e) => {
      device?.destroy();
      done(`native harness fault: ${e?.name}: ${e?.message}`);
    },
  );
  return null;
};
