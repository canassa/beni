const kept = new Map();
export const register = (t, f) => {
  kept.set(t, f);
  return t;
};
export const run = (t) => kept.get(t)([]);
