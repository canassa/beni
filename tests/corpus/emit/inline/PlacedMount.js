import { Inline$root, Inline$own } from "./_platform/Inline.mjs";
const PlacedMount$main = ($id$1) => {
  const $root$2 = Inline$root("app");
  const $init$3 = {};
  const $box$6 = $root$2.cloneNode();
  $box$6.innerHTML = "<main><h1>Hello";
  const $node$5 = $box$6.lastChild;
  Inline$own(() => {
    $node$5.remove();
  });
  $root$2.append($node$5);
};
export { PlacedMount$main };
//# sourceMappingURL=PlacedMount.mjs.map
