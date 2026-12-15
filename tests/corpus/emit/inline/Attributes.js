import { Inline$root, Inline$own, Inline$toggle, Inline$entry, Inline$style, Inline$classes, Inline$styles, Inline$safeUrl, Inline$prop, Inline$passes, Inline$on, Inline$first } from "./_platform/Inline.mjs";
import { Basics$append } from "./_core/Basics.mjs";
import { List$push } from "./_core/List.mjs";
const Attributes$main = ($id$1) => {
  const $root$2 = Inline$root(undefined);
  const $t$3 = [];
  const $t$4 = [];
  const $init$5 = { classes: $t$3, color: "red", danger: false, on: false, styles: $t$4, text: "", url: "#" };
  let $model$6 = $init$5;
  $root$2.insertAdjacentHTML("beforeend", "<main><table><tbody><tr class=row style=font-size:12px><td>x</tbody></table><p>x</p><form><input><a>link</a><b>");
  const $node$7 = $root$2.lastChild;
  Inline$own(() => {
    $node$7.remove();
  });
  const $elements$8 = $node$7.querySelectorAll("*");
  const $table$9 = [[[], [], [], [], [], [], []]];
  Inline$entry(() => {
    const $t$10 = $model$6.danger;
    Inline$toggle($elements$8[2], "danger", $t$10);
  }, $table$9[0][2]);
  Inline$entry(() => {
    const $t$11 = $model$6.color;
    Inline$style($elements$8[2], "color", $t$11);
  }, $table$9[0][1]);
  Inline$entry(() => {
    const $t$12 = $model$6.classes;
    Inline$classes($elements$8[4], $t$12);
  }, $table$9[0][0]);
  Inline$entry(() => {
    const $t$13 = $model$6.styles;
    Inline$styles($elements$8[4], $t$13);
  }, $table$9[0][4]);
  Inline$entry(() => {
    const $t$14 = $model$6.url;
    const $attributeNode$15 = $elements$8[5];
    const $attributeValue$16 = Inline$safeUrl($t$14);
    if ($attributeNode$15.getAttribute("action") !== $attributeValue$16) {
      $attributeNode$15.setAttribute("action", $attributeValue$16);
    }
    const $t$17 = $model$6.url;
    const $attributeNode$18 = $elements$8[7];
    const $attributeValue$19 = Inline$safeUrl($t$17);
    if ($attributeNode$18.getAttribute("href") !== $attributeValue$19) {
      $attributeNode$18.setAttribute("href", $attributeValue$19);
    }
    const $t$20 = $model$6.url;
    const $attributeNode$21 = $elements$8[8];
    const $attributeValue$22 = Inline$safeUrl($t$20);
    if ($attributeNode$21.getAttribute("src") !== $attributeValue$22) {
      $attributeNode$21.setAttribute("src", $attributeValue$22);
    }
  }, $table$9[0][6]);
  Inline$entry(() => {
    const $t$23 = $model$6.text;
    Inline$prop($elements$8[6], $t$23);
  }, $table$9[0][5]);
  Inline$entry(() => {
    const $t$24 = $model$6.on;
    Inline$prop($elements$8[6], $t$24, "checked");
  }, $table$9[0][3]);
  const $onKey$35 = ($value$26) => {
    const $before$27 = $model$6;
    const $t$28 = !$before$27.danger;
    const $t$29 = Basics$append($before$27.color, "0");
    const $t$30 = List$push($before$27.classes, { a: "x", b: true });
    const $t$31 = List$push($before$27.styles, { a: "margin", b: "0" });
    const $t$32 = Basics$append($before$27.text, "a");
    const $t$33 = !$before$27.on;
    const $t$34 = Basics$append($before$27.url, "a");
    $before$27.danger = $t$28, $before$27.color = $t$29, $before$27.classes = $t$30, $before$27.styles = $t$31, $before$27.text = $t$32, $before$27.on = $t$33, $before$27.url = $t$34, $before$27;
    Inline$passes($table$9[0]);
  };
  const $dispatch$25 = ($msg$36) => {
    $onKey$35($msg$36);
    return;
  };
  Inline$on($node$7, $dispatch$25, undefined, () => null);
  Inline$first();
};
export { Attributes$main };
//# sourceMappingURL=Attributes.mjs.map
