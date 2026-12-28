export const peek = (l) => l.length;
let noted0 = -1;
export const later = (f) => {
  setTimeout(() => f(null), 10);
};
export const note = (n) => {
  noted0 = n;
};
export const noted = (u) => noted0;
