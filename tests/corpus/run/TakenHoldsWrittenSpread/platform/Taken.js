// A pattern's rest is a view, read through `$plain()` (backend.md §4).
export const takeAt = (xs, i) => (Array.isArray(xs) ? xs : xs.$plain())[i];
