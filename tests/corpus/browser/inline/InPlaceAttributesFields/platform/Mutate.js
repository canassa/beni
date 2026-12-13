export const classes = x => {
  x[0] = { a: x[0].a === "before" ? "after" : "before", b: true };
  return x;
};
export const styles = x => {
  const on = x[0].a === "background-color";
  x[0] = { a: on ? "color" : "background-color", b: on ? "blue" : "red" };
  return x;
};
