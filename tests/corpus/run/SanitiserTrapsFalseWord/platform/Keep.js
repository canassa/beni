let kept = null;
export const hold = (xs) => {
  kept = xs;
};
export const first = (u) => kept[0];
export const say = (s) => {
  console.log(s);
};
