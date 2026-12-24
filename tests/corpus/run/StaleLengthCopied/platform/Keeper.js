let held = [];
export const keep = (xs) => {
  held = xs;
  return 0;
};
export const kept = (_) => structuredClone(held);
