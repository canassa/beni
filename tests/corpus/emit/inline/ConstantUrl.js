import { Inline$root, Inline$own, Inline$safeUrl, Inline$entry, Inline$first } from "./_platform/Inline.mjs";
const ConstantUrl$main = ($id$1) => {
  const $root$2 = Inline$root(undefined);
  const $init$3 = null;
  let $model$4 = $init$3;
  const $box$6 = $root$2.cloneNode();
  $box$6.innerHTML = "<nav><a href=#/>All</a><a href>none</a><a>nbsp";
  const $node$5 = $box$6.lastChild;
  Inline$own(() => {
    $node$5.remove();
  });
  const $element$7 = $node$5.childNodes[2];
  Inline$entry(() => {
    const $attributeNode$9 = $element$7;
    const $attributeValue$10 = Inline$safeUrl(" javascript:x");
    if ($attributeNode$9.getAttribute("href") !== $attributeValue$10) {
      $attributeNode$9.setAttribute("href", $attributeValue$10);
    }
  }, []);
  Inline$first();
  $root$2.append($node$5);
};
export { ConstantUrl$main };
//# sourceMappingURL=ConstantUrl.mjs.map
