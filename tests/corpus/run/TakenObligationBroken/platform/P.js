// A list is an array or a pattern's rest view of one (`backend.md` §4). An
// index outside the list answers no element of it.
const at = (xs, i) => (i < 0 || i >= xs.length ? undefined : Array.isArray(xs) ? xs[i] : xs.b[xs.o + i]);
export const takeAt = (xs, i) => at(xs, i);
export const elemAt = (xs, i) => at(xs, i);
export const dtake = (d, i) => (i < 0 || i >= d.entries.length ? undefined : d.entries[i][1]);
export const elemAtShallow = (xs, i) => at(xs, i);
