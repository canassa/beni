export const keep = (r) => { globalThis.kept = r; return 0; };
export const keep2 = (r, n) => { globalThis.kept = r; return n; };
export const peekLen = (u) => globalThis.kept.init().length;
