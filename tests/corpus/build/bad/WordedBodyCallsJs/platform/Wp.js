// The sibling JavaScript of `Wp.beni` (docs/design/boundary.md §4): a
// function that calls what it is handed, which no walk sees.
export const later = (u) => (f) => f(null);
