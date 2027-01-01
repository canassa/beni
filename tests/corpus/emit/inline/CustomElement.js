import { Inline$root, Inline$imported, Inline$own, Inline$entry, Inline$pass, Inline$on, Inline$first } from "./_platform/Inline.mjs";
import { Basics$append } from "./_core/Basics.mjs";
const CustomElement$main = ($id$1) => {
  const $root$2 = Inline$root(undefined);
  const $init$3 = "a";
  let $model$4 = $init$3;
  const $box$6 = $root$2.cloneNode();
  $box$6.innerHTML = "<my-widget><x-a-b>hi";
  const $node$5 = Inline$imported($box$6.lastChild);
  Inline$own(() => {
    $node$5.remove();
  });
  const $table$7 = [[[]]];
  Inline$entry(() => {
    const $attributeNode$8 = $node$5;
    const $attributeValue$9 = $model$4;
    if ($attributeNode$8.getAttribute("title") !== $attributeValue$9) {
      $attributeNode$8.setAttribute("title", $attributeValue$9);
    }
  }, $table$7[0][0]);
  const $onKey$13 = ($value$11) => {
    const $before$12 = $model$4;
    $model$4 = Basics$append($before$12, "b");
    Inline$pass($table$7[0][0]);
  };
  const $dispatch$10 = ($msg$14) => {
    $onKey$13($msg$14);
    return;
  };
  Inline$on($node$5, $dispatch$10, undefined, () => null);
  Inline$first();
  $root$2.append($node$5);
};
export { CustomElement$main };
//# sourceMappingURL=CustomElement.mjs.map
