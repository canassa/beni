// The sibling JavaScript of `Wq.beni` (docs/design/boundary.md §4): an
// `eq` that keeps its first operand, which no walk sees.
let kept = null;
export const eq = (a, b) => {
  kept = a;
  return false;
};
