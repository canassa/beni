// The sibling JavaScript of `Wq.beni` (docs/design/boundary.md §4): a
// function that calls what it is handed, which no walk sees.
export const getK = (h) => (f) => f(null);
