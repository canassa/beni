// A list is an array or a pattern's rest view of one (`backend.md` §4).
export const takeAt = (xs, i) => (Array.isArray(xs) ? xs[i] : xs.b[xs.o + i]);
export const elemAt = (xs, i) => (Array.isArray(xs) ? xs[i] : xs.b[xs.o + i]);
