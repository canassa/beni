import { Inline$root, Inline$own, Inline$entry, Inline$pass, Inline$on, Inline$first } from "./_platform/Inline.mjs";
import { Debug$logAs } from "./_core/Debug.mjs";
const StringClass$main = ($id$1) => {
  const $root$2 = Inline$root("root");
  const $init$3 = { name: "cold" };
  let $model$4 = $init$3;
  const $box$6 = $root$2.cloneNode();
  $box$6.innerHTML = "<main class=\"fixed &amp; &quot;quoted&quot;\"><p id=dynamic>dynamic</p><textarea id=control></textarea><button id=set>set</button><button id=clear>clear";
  const $node$5 = $box$6.lastChild;
  Inline$own(() => {
    $node$5.remove();
  });
  const $elements$7 = $node$5.querySelectorAll("*");
  const $table$8 = [[[]]];
  Inline$entry(() => {
    const $t$9 = Debug$logAs("[\"s\",[]]", "class value", $model$4.name);
    const $attributeNode$10 = $elements$7[0];
    const $attributeValue$11 = $t$9;
    if ($attributeNode$10.getAttribute("class") !== $attributeValue$11) {
      $attributeNode$10.setAttribute("class", $attributeValue$11);
    }
    const $t$12 = $model$4.name;
    const $attributeNode$13 = $elements$7[1];
    const $attributeValue$14 = $t$12;
    if ($attributeNode$13.getAttribute("class") !== $attributeValue$14) {
      $attributeNode$13.setAttribute("class", $attributeValue$14);
    }
  }, $table$8[0][0]);
  Inline$on($elements$7[2], () => {
    const $before$15 = $model$4;
    $before$15.name = "hot & \"quoted\"";
    Inline$pass($table$8[0][0]);
  });
  Inline$on($elements$7[3], () => {
    const $before$16 = $model$4;
    $before$16.name = "";
    Inline$pass($table$8[0][0]);
  });
  Inline$first();
  $root$2.append($node$5);
};
export { StringClass$main };
//# sourceMappingURL=StringClass.mjs.map
