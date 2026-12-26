// prng.mjs: the seeded random source of this folder's generators, a 32-bit integer generator (mulberry32) on
// `Math.imul`, so no step rounds.
//
// Most generators of the blind rounds had a linear congruential step on floats, `seed * 1103515245 + 12345`.
// The product passes 2⁵³, so its low bits were rounded away, and the sequence fell into short cycles: for one
// seed, gen-mw wrote 141 distinct programs of 300, gen-upd 153, rf 166, and gen-ra 264 of 600 (#3237). Every step
// here is exact, and its period is 2³².
//
// `prng(seed)` answers a function that answers the next number, an integer in [0, 2³²). `below(next, n)` is
// one in [0, n), and `unit(next)` one in [0, 1).
export function prng(seed) {
  let s = Number(seed) >>> 0;
  return () => {
    s = (s + 0x6d2b79f5) >>> 0;
    let t = s;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return (t ^ (t >>> 14)) >>> 0;
  };
}

export const below = (next, n) => next() % n;
export const unit = (next) => next() / 4294967296;
