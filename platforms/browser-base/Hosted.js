// The sibling JavaScript of `Hosted.beni` (docs/design/boundary.md §4): one
// export per `foreign` value. The keys' comparers live here, by their type's
// identity, so that `compare` runs only a comparer `register` stored: a key
// type's own `compare`, never one read from a key (boundary.md §9.8.3,
// amended 2026-11-17).

const comparers = new Map();

// Store `c` as the comparer of the type whose identity is `t`; answer `t`.
export const register = (t, c) => {
  comparers.set(t, c);
  return t;
};

// The order of two keys `{ t, v }`, an `Order`, which a `foreign` names and
// so has its tag in every build (boundary.md §4, *What JavaScript may read of
// a beni value*): by their types' identities, then by the type's comparer. A
// key whose identity has no comparer is a bug in beni: it stops the program
// with a defect.
export const compare = (a, b) => {
  if (a === b) return "EQ";
  const t = a.t;
  const u = b.t;
  if (t !== u) return t < u ? "LT" : "GT";
  const c = comparers.get(t);
  if (c === undefined) throw new Error("Hosted.compare: no comparer");
  return c(a.v, b.v);
};
