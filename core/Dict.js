// The sibling JavaScript of `Dict.beni` (docs/design/boundary.md §4): the
// ordered storage of `backend.md` §4, *Ordered dictionaries*. A dictionary is
// `{ entries, index }`: `entries` holds private `[key, value]` pairs in
// insertion order, and `index` maps each key to its pair, so a lookup or a
// replacement touches no position and a removal rewrites no later one.
// Keys are `Int` or `String`, which `Map` compares by value (SameValueZero:
// `-0` and `0` are one key). Nothing here can fail, so nothing catches.
//
// The writers edit the storage they are given and answer it (`backend.md`
// §4, *Every platform edits in place*, amended 2026-12-23, item 2). A call
// of one that the ownership checker accepted is that call; every other call
// copies its base with `copy` first, at the call (`src/own/KeyedWriter.zig`),
// so no build writes a dictionary in place that the checker did not judge
// (`ownership-kernel.md` §12). `copy` is the one writer here that answers
// new storage.

const pairOf = (d, k) => d.index.get(k);

const cloned = (d) => {
  const entries = new Array(d.entries.length);
  const index = new Map();
  for (let i = 0; i < entries.length; i++) {
    const pair = [d.entries[i][0], d.entries[i][1]];
    entries[i] = pair;
    index.set(pair[0], pair);
  }
  return { entries, index };
};

export const empty = (_) => ({ entries: [], index: new Map() });
export const size = (d) => d.entries.length;
export const has = (d, k) => d.index.has(k);
export const valueFor = (d, k) => pairOf(d, k)[1];
export const keyIndex = (d, i) => d.entries[i][0];
export const isIndex = (d, i) => Number.isInteger(i) && i >= 0 && i < d.entries.length;
export const valueAt = (d, i) => d.entries[i][1];
export const traverseAt = (d, i) => d.entries[i][1];
// SameValueZero, as the index's `Map` identifies keys.
export const keySame = (a, b) => a === b || (a !== a && b !== b);
export const copy = (d) => cloned(d);

// A new key at the end, or the value at a key that is there replaced.
export const put = (d, k, v) => {
  const pair = pairOf(d, k);
  if (pair === undefined) {
    const fresh = [k, v];
    d.index.set(k, fresh);
    d.entries.push(fresh);
  } else {
    pair[1] = v;
  }
  return d;
};

export const insert = (d, k, v) => put(d, k, v);

export const remove = (d, k) => {
  const pair = pairOf(d, k);
  if (pair === undefined) return d;
  d.entries.splice(d.entries.indexOf(pair), 1);
  d.index.delete(k);
  return d;
};

export const swap = (d, a, b) => {
  const p = pairOf(d, a);
  const q = pairOf(d, b);
  if (p === undefined || q === undefined || p === q) return d;
  const i = d.entries.indexOf(p);
  const j = d.entries.indexOf(q);
  d.entries[i] = q;
  d.entries[j] = p;
  return d;
};

export const insertAt = (d, at, k, v) => {
  const old = pairOf(d, k);
  if (old !== undefined) d.entries.splice(d.entries.indexOf(old), 1);
  // `at > 0` is false for NaN, which an Int can be: it clamps to 0.
  const i = at > 0 ? Math.min(Math.trunc(at), d.entries.length) : 0;
  const pair = [k, v];
  d.entries.splice(i, 0, pair);
  d.index.set(k, pair);
  return d;
};

// The entries in the order `keys` names, a permutation of `d`'s keys that
// `sortBy` made. Each pair is read from the index, so the entries array is
// rewritten in place.
export const permute = (d, keys) => {
  const ks = Array.isArray(keys) ? keys : keys.$plain();
  for (let i = 0; i < ks.length; i++) d.entries[i] = d.index.get(ks[i]);
  return d;
};
