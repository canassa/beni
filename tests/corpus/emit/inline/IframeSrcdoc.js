import { Inline$root, Inline$own, Inline$entry, Inline$pass, Inline$on, Inline$first } from "./_platform/Inline.mjs";
import { Basics$append } from "./_core/Basics.mjs";
const IframeSrcdoc$main = ($id$1) => {
  const $root$2 = Inline$root(undefined);
  const $init$3 = "<p>a</p>";
  let $model$4 = $init$3;
  const $box$6 = $root$2.cloneNode();
  $box$6.innerHTML = "<main><iframe sandbox srcdoc=\"&lt;p title=&quot;a &amp; b&quot;>x&lt;/p>&lt;script>alert(1)&lt;/script>&lt;/iframe>\"></iframe><iframe sandbox>";
  const $node$5 = $box$6.lastChild;
  Inline$own(() => {
    $node$5.remove();
  });
  const $element$7 = $node$5.childNodes[1];
  const $table$8 = [[[]]];
  Inline$entry(() => {
    const $attributeNode$9 = $element$7;
    const $attributeValue$10 = $model$4;
    if ($attributeNode$9.getAttribute("srcdoc") !== $attributeValue$10) {
      $attributeNode$9.setAttribute("srcdoc", $attributeValue$10);
    }
  }, $table$8[0][0]);
  const $onKey$14 = ($value$12) => {
    const $before$13 = $model$4;
    $model$4 = Basics$append($before$13, "<p>b</p>");
    Inline$pass($table$8[0][0]);
  };
  const $dispatch$11 = ($msg$15) => {
    $onKey$14($msg$15);
    return;
  };
  Inline$on($node$5, $dispatch$11, undefined, () => null);
  Inline$first();
  $root$2.append($node$5);
};
export { IframeSrcdoc$main };
//# sourceMappingURL=IframeSrcdoc.mjs.map
