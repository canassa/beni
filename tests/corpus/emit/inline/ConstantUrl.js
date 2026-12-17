import { Inline$root, Inline$own, Inline$safeUrl, Inline$entry, Inline$first } from "./_platform/Inline.mjs";
const ConstantUrl$main = ($id$1) => {
  const $root$2 = Inline$root(undefined);
  const $init$3 = null;
  let $model$4 = $init$3;
  $root$2.insertAdjacentHTML("beforeend", "<nav><a href=#/>All</a><a href>none</a><a>nbsp");
  const $node$5 = $root$2.lastChild;
  Inline$own(() => {
    $node$5.remove();
  });
  const $element$6 = $node$5.childNodes[2];
  Inline$entry(() => {
    const $attributeNode$8 = $element$6;
    const $attributeValue$9 = Inline$safeUrl(" javascript:x");
    if ($attributeNode$8.getAttribute("href") !== $attributeValue$9) {
      $attributeNode$8.setAttribute("href", $attributeValue$9);
    }
  }, []);
  Inline$first();
};
export { ConstantUrl$main };
//# sourceMappingURL=ConstantUrl.mjs.map
