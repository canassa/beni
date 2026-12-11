import { Inline$root, Inline$own, Inline$entry, Inline$pass, Inline$on, Inline$first } from "./_platform/Inline.mjs";
import { Basics$append } from "./_core/Basics.mjs";
const IframeSrcdoc$main = ($id$1) => {
  const $root$2 = Inline$root(undefined);
  const $init$3 = "<p>a</p>";
  let $model$4 = $init$3;
  $root$2.insertAdjacentHTML("beforeend", "<main><iframe sandbox srcdoc=\"&lt;p title=&quot;a &amp; b&quot;>x&lt;/p>&lt;script>alert(1)&lt;/script>&lt;/iframe>\"></iframe><iframe sandbox>");
  const $node$5 = $root$2.lastChild;
  Inline$own(() => {
    $node$5.remove();
  });
  const $element$6 = $node$5.childNodes[1];
  const $table$7 = [[[]]];
  Inline$entry(() => {
    const $attributeNode$8 = $element$6;
    const $attributeValue$9 = $model$4;
    if ($attributeNode$8.getAttribute("srcdoc") !== $attributeValue$9) {
      $attributeNode$8.setAttribute("srcdoc", $attributeValue$9);
    }
  }, $table$7[0][0]);
  const $onKey$13 = ($value$11) => {
    const $before$12 = $model$4;
    $model$4 = Basics$append($before$12, "<p>b</p>");
    Inline$pass($table$7[0][0]);
  };
  const $dispatch$10 = ($msg$14) => {
    $onKey$13($msg$14);
    return;
  };
  Inline$on($node$5, $dispatch$10, undefined, () => null);
  Inline$first();
};
export { IframeSrcdoc$main };
//# sourceMappingURL=IframeSrcdoc.mjs.map
