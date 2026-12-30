// The stale-read sanitiser for lists (docs/design/ownership-v2.md §7.3). The
// compiler writes this file as `_core/_sanitize.mjs` only under the hidden,
// test-only `--sanitize-lists`, and only when a module it wrote imports it.
//
// An accepted list write is copy-and-poison. The writer runs on a fresh plain
// copy of its base, and when it returns, the old base is made a value whose
// every read throws. A holder older than the write then holds the old list, and
// it traps where it reads it, which is exactly a read that an in-place write
// would make stale. The writer's other operands, and every read its callback
// makes, run before the poison, as they run before the store of an in-place
// write. A program that runs clean under it reads no old version of any list
// it writes, so its in-place run prints the same.
//
// A list is a plain array or a view `{ b, o, length, p, $plain }`
// (`core/List.beni`). `core/List`'s writers edit the array they are given;
// here each runs on a fresh copy, so the base is left to poison.
//
// - A plain array loses its elements, and its `length` becomes the written
//   list's: JavaScript makes an array's `length` non-configurable, so it
//   cannot throw, but it can say what an in-place write would have left
//   there. A read of the length that a foreign sibling makes then answers
//   what the in-place run answers, and the program's output differs from its
//   golden; a read past it traps. An own `$stale` property throws where the
//   array is copied without reading it. Every length read goes through `len`,
//   which traps on a poisoned plain array: every `.length` the compiler
//   lowers, in every module, core and the platforms included, and every one
//   in core's own JavaScript (`List.length` as a function value). A
//   platform's hand-written JavaScript reads its lists as they are. A view
//   made before the write is not the array the write poisons: it answers its
//   own length, which is what it answers in place.
//   Each index is a hole, and a hole is read from the prototype, which is a
//   proxy that throws. So does every method the array is read through
//   (`slice`, `concat`, the iterator).
// - A view's own properties throw, `length` included, and its base array is
//   poisoned as well: a view aliases its base's cells.
//
// A poisoned list traps where it is read, but `===` reads nothing. So each
// write also links its base to what it answered, and `same`, which `Js.same`
// outside core lowers to, traps where the two operands are distinct here and
// one object in place (research report 140): a value kept from before an
// in-place write compares equal to the written list there, and the program
// would decide otherwise.

const stale = (site, what) => {
  throw new Error(`beni: a stale read of a list (${what}), which ${site} changed in place`);
};

const trap = (site) =>
  new Proxy(Object.create(null), {
    get: (_, key) => stale(site, `read ${String(key)}`),
    has: (_, key) => stale(site, `test ${String(key)}`),
  });

// The site that made each poisoned plain array stale, for `len`.
const staleSites = new WeakMap();

// The identity trap (research report 140). In place, a write answers its
// base: the old list and the new are one object. Here they are two, so an
// identity compare of the two answers what no in-place run answers. Each
// written base that is not a view (a view is never written in place: its
// write makes a new array) is linked to what its write answered, with the
// site; `same` follows the links to the list each operand is now, in place.
//
// A lineage of writes — `acc` pushed again and again by a fold — shares one
// cell, which holds only the newest list: each base keeps its site and the
// cell, never the list that replaced it. A base still held (a fold's first
// `[]`, which the frame of `foldl` keeps) then keeps one cell alive, not
// every poisoned list after it, which a chain of links did: O(n²) memory
// over a fold of n pushes, now that each write copies a plain array.
const successors = new WeakMap();

// The cell of each list a write answered, for the write of it that follows.
const cellOf = new WeakMap();

const link = (base, result, site) => {
  const cell = cellOf.get(base) ?? { current: null };
  cell.current = result;
  if (typeof result === "object" && result !== null) cellOf.set(result, cell);
  successors.set(base, { cell, site });
};

const latest = (v) => {
  while (typeof v === "object" && v !== null && successors.has(v)) {
    const next = successors.get(v).cell.current;
    if (next === v) break;
    v = next;
  }
  return v;
};

const poisonArray = (a, site, n = a.length) => {
  const again = staleSites.has(a);
  staleSites.set(a, site);
  a.length = 0;
  a.length = n;
  // A copy made natively (`structuredClone`, `postMessage`, a spread of the
  // object) reads the own properties and nothing of the prototype, so one
  // own property throws.
  if (!again) Object.defineProperty(a, "$stale", { get: () => stale(site, "copy"), enumerable: true });
  Object.setPrototypeOf(a, trap(site));
};

const poisonObject = (o, site) => {
  for (const key of Reflect.ownKeys(o)) {
    Object.defineProperty(o, key, { get: () => stale(site, `read ${String(key)}`), configurable: false });
  }
};

// `n`: the written list's length, which a plain base takes.
const poison = (xs, site, n) => {
  if (Array.isArray(xs)) return poisonArray(xs, site, n);
  // A view: every part is read before any is poisoned.
  const { b, p } = xs;
  poisonObject(xs, site);
  for (const a of [b, p]) if (Array.isArray(a)) poisonArray(a, site);
};

// The list a write runs on: a fresh plain copy of `xs`, which shares none of
// the storage `poison` poisons.
const fresh = (xs) => (Array.isArray(xs) ? xs.slice() : xs.$plain().slice());

// Dictionaries and sets (`ownership-kernel.md` §12): a `Dict` is a header
// `{ entries, index }` (`core/Dict.js`), and a `Set` is a box around one
// (a constructor's object, or, unboxed, the header itself). A site names a
// writer of `Dict` or `Set` by its first word.
const keyedSite = (site) => /^`(Dict|Set)\./.test(site);

const isHeader = (x) => typeof x === "object" && x !== null && x.index instanceof Map && Array.isArray(x.entries);

// The header a dictionary or a set holds.
const headerOf = (x) => {
  if (isHeader(x)) return x;
  for (const key of Reflect.ownKeys(x)) if (isHeader(x[key])) return x[key];
  throw new Error("beni: the sanitiser met a dictionary it cannot read");
};

const cloneHeader = (d) => {
  const entries = d.entries.map((pair) => [pair[0], pair[1]]);
  return { entries, index: new Map(entries.map((pair) => [pair[0], pair])) };
};

// A fresh copy of a dictionary or a set: a writer run on it shares no
// storage with the base, which is poisoned after.
const freshKeyed = (x) => {
  if (isHeader(x)) return cloneHeader(x);
  const box = { ...x };
  for (const key of Reflect.ownKeys(box)) if (isHeader(box[key])) box[key] = cloneHeader(box[key]);
  return box;
};

// The old dictionary or set loses its storage: every read of it traps,
// where an in-place run would read what the write left.
const poisonKeyed = (x, site) => {
  const h = headerOf(x);
  const { entries } = h;
  poisonObject(h, site);
  poisonArray(entries, site);
  if (h !== x) poisonObject(x, site);
};

// `List.<writer>(base, …rest)` under the sanitiser: `site` names the write.
// A base already poisoned traps here, where the copy reads it.
export const list = (site, writer, base, ...rest) => settle(base, start(site, writer, base, ...rest), site);

// The first half of a write: the writer runs on a fresh copy. A write that
// may park (a suspendable twin, `name$s`) is lowered as `start`, the wait,
// then `settle` with the answer, so the base is poisoned once the writer
// is done, as an in-place store comes after its callback returns.
export const start = (site, writer, base, ...rest) => writer(keyedSite(site) ? freshKeyed(base) : fresh(base), ...rest);

// The second half: the old base poisoned, and linked to the answer.
export const settle = (base, result, site) => {
  if (keyedSite(site)) {
    poisonKeyed(base, site);
    link(base, result, site);
    return result;
  }
  const view = !Array.isArray(base);
  poison(base, site, result.length);
  if (!view) link(base, result, site);
  return result;
};

// `[ x, …xs, … ]`: an item before a construction's base. In place it goes
// in front of the base, so the answer is the base (`backend.md` §4,
// *Writes*); here it is a new list, linked to the written base's answer.
export const front = (x, xs, site) => {
  const result = [x, ...(Array.isArray(xs) ? xs : xs.$plain())];
  if (Array.isArray(xs)) link(xs, result, site);
  return result;
};

// A writer handed on as a value (`apply List.push xs`): each call of it is a
// write under the sanitiser.
export const writer = (site, f) => (base, ...rest) => list(site, f, base, ...rest);

// A writer that takes a callback, handed on as its suspendable twin (its
// callback may park): the write runs on a fresh copy, and the base is
// poisoned once the answer is there, after the wait where the callback
// parks. `andThen` is core's `Task.andThen`, which hands a value that is
// there to its continuation at once.
export const writerWait = (site, f, andThen) => (base, ...rest) => andThen(start(site, f, base, ...rest), (a) => settle(base, a, site));

// `xs.length` under the sanitiser. A stale plain array answers its length
// without throwing, so a read of it that goes through here traps. A view
// throws on its own.
export const len = (xs) => {
  if (Array.isArray(xs) && staleSites.has(xs)) stale(staleSites.get(xs), "read length");
  return xs.length;
};

// Records (research report 142). In place, an update writes its base's own
// object: every name the program kept of it is one object. Here an update
// makes a copy, so the objects of one in-place identity are one group, the
// newest last. A name older than the newest reads the newest's fields in
// place: each field whose value differs from the newest's (`Object.is`) is poisoned on it,
// so a read of it traps where an in-place run would read another value.
// `same` traps an identity compare of two members of one group.
const groups = new WeakMap();

//
// `values` holds the fields the update names. The copy takes each of them
// from it and every other field from the base, in the base's order; a field
// the update names is not read of the base, since in place the update writes
// it and reads nothing of it (`ownership-kernel.md` §11 item 3).
export const record = (base, values, site) => {
  const copy = {};
  for (const key of Object.keys(base)) copy[key] = Object.hasOwn(values, key) ? values[key] : base[key];
  for (const key of Object.keys(values)) if (!Object.hasOwn(copy, key)) copy[key] = values[key];
  let group = groups.get(base);
  if (group === undefined) {
    group = { members: [base], live: new Map() };
    groups.set(base, group);
  }
  // `live` holds, for each field, the members whose field is not poisoned
  // yet, and they all hold one value of it: an update poisons each that
  // differs from its copy's. So the update compares one of them and
  // poisons the field of all of them or of none, and each member's field
  // is poisoned once: no update walks the whole group (#3423).
  for (const key of Reflect.ownKeys(copy)) {
    let live = group.live.get(key);
    // The first update of this field in the group reads every member; a
    // later one reads one member of `live`, which speaks for all of them.
    const first = live === undefined;
    if (first) {
      live = group.members.filter((old) => {
        const d = Object.getOwnPropertyDescriptor(old, key);
        return d !== undefined && d.get === undefined;
      });
    }
    // `Object.is`: a NaN that no write changed is the same value, and a
    // field written from `0` to `-0` is not (research report 165).
    const holds = (old) => Object.is(Object.getOwnPropertyDescriptor(old, key).value, copy[key]);
    const changed = first ? live.filter((old) => !holds(old)) : live.length !== 0 && !holds(live[0]) ? live : [];
    for (const old of changed) {
      Object.defineProperty(old, key, {
        get: () => {
          throw new Error(`beni: a stale read of a record (read ${String(key)}), which ${site} changed in place`);
        },
        configurable: false,
      });
    }
    const kept = changed === live ? [] : changed.length === 0 ? live : live.filter((old) => !changed.includes(old));
    kept.push(copy);
    group.live.set(key, kept);
  }
  group.members.push(copy);
  groups.set(copy, group);
  return copy;
};

// `Js.same a b` outside core under the sanitiser: `a === b`, or a trap when
// an in-place run would answer otherwise, which is when the two are
// distinct here and one list in place: one was kept before a write that
// answered the other, or both were. A compare whose answer an in-place
// write cannot change answers as `===` does.
export const same = (a, b) => {
  if (a !== b && typeof a === "object" && a !== null && groups.has(a) && groups.get(a) === groups.get(b)) {
    throw new Error(`beni: an identity compare of a record that an update changed in place since it was kept`);
  }
  if (a !== b && typeof a === "object" && a !== null && latest(a) === latest(b)) {
    const kept = successors.has(a) ? a : b;
    throw new Error(`beni: an identity compare of a list that ${successors.get(kept).site} changed in place since it was kept`);
  }
  return a === b;
};

// A writer of `Dict` or `Set` that takes evidence first (`sortBy`): its base
// is argument `k`. The writer runs on a fresh copy, and the base is then
// poisoned and linked, as `list` does.
export const listAt = (site, writer, k, ...args) => {
  const base = args[k];
  args[k] = freshKeyed(base);
  return settle(base, writer(...args), site);
};

// The first half of such a write that may park (its callback may wait):
// the writer runs on a fresh copy, and `settle` takes its answer.
export const startAt = (site, writer, k, ...args) => {
  args[k] = freshKeyed(args[k]);
  return writer(...args);
};
