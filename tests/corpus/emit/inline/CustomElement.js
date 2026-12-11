import { Inline$root, Inline$own, Inline$entry, Inline$pass, Inline$on, Inline$first } from "./_platform/Inline.mjs";
import { Basics$append } from "./_core/Basics.mjs";
const CustomElement$main = ($id$1) => {
  const $root$2 = Inline$root(undefined);
  const $init$3 = "a";
  let $model$4 = $init$3;
  $root$2.insertAdjacentHTML("beforeend", "<my-widget><x-a-b>hi");
  const $node$5 = $root$2.lastChild;
  Inline$own(() => {
    $node$5.remove();
  });
  const $table$6 = [[[]]];
  Inline$entry(() => {
    const $attributeNode$7 = $node$5;
    const $attributeValue$8 = $model$4;
    if ($attributeNode$7.getAttribute("title") !== $attributeValue$8) {
      $attributeNode$7.setAttribute("title", $attributeValue$8);
    }
  }, $table$6[0][0]);
  const $onKey$12 = ($value$10) => {
    const $before$11 = $model$4;
    $model$4 = Basics$append($before$11, "b");
    Inline$pass($table$6[0][0]);
  };
  const $dispatch$9 = ($msg$13) => {
    $onKey$12($msg$13);
    return;
  };
  Inline$on($node$5, $dispatch$9, undefined, () => null);
  Inline$first();
};
export { CustomElement$main };
//# sourceMappingURL=CustomElement.mjs.map
