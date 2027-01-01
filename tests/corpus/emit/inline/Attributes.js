import { Inline$root, Inline$own, Inline$toggle, Inline$entry, Inline$style, Inline$classes, Inline$styles, Inline$safeUrl, Inline$prop, Inline$passes, Inline$on, Inline$first } from "./_platform/Inline.mjs";
import { Basics$append } from "./_core/Basics.mjs";
import { List$push } from "./_core/List.mjs";
const Attributes$main = ($id$1) => {
  const $root$2 = Inline$root(undefined);
  const $t$3 = [];
  const $t$4 = [];
  const $init$5 = { classes: $t$3, color: "red", danger: false, on: false, styles: $t$4, text: "", url: "#" };
  let $model$6 = $init$5;
  const $box$8 = $root$2.cloneNode();
  $box$8.innerHTML = "<main><table><tbody><tr class=row style=font-size:12px><td>x</tbody></table><p>x</p><form><input><a>link</a><b>";
  const $node$7 = $box$8.lastChild;
  Inline$own(() => {
    $node$7.remove();
  });
  const $elements$9 = $node$7.querySelectorAll("*");
  const $table$10 = [[[], [], [], [], [], [], []]];
  Inline$entry(() => {
    const $t$11 = $model$6.danger;
    Inline$toggle($elements$9[2], "danger", $t$11);
  }, $table$10[0][2]);
  Inline$entry(() => {
    const $t$12 = $model$6.color;
    Inline$style($elements$9[2], "color", $t$12);
  }, $table$10[0][1]);
  Inline$entry(() => {
    const $t$13 = $model$6.classes;
    Inline$classes($elements$9[4], $t$13);
  }, $table$10[0][0]);
  Inline$entry(() => {
    const $t$14 = $model$6.styles;
    Inline$styles($elements$9[4], $t$14);
  }, $table$10[0][4]);
  Inline$entry(() => {
    const $t$15 = $model$6.url;
    const $attributeNode$16 = $elements$9[5];
    const $attributeValue$17 = Inline$safeUrl($t$15);
    if ($attributeNode$16.getAttribute("action") !== $attributeValue$17) {
      $attributeNode$16.setAttribute("action", $attributeValue$17);
    }
    const $t$18 = $model$6.url;
    const $attributeNode$19 = $elements$9[7];
    const $attributeValue$20 = Inline$safeUrl($t$18);
    if ($attributeNode$19.getAttribute("href") !== $attributeValue$20) {
      $attributeNode$19.setAttribute("href", $attributeValue$20);
    }
    const $t$21 = $model$6.url;
    const $attributeNode$22 = $elements$9[8];
    const $attributeValue$23 = Inline$safeUrl($t$21);
    if ($attributeNode$22.getAttribute("src") !== $attributeValue$23) {
      $attributeNode$22.setAttribute("src", $attributeValue$23);
    }
  }, $table$10[0][6]);
  Inline$entry(() => {
    const $t$24 = $model$6.text;
    Inline$prop($elements$9[6], $t$24);
  }, $table$10[0][5]);
  Inline$entry(() => {
    const $t$25 = $model$6.on;
    Inline$prop($elements$9[6], $t$25, "checked");
  }, $table$10[0][3]);
  const $onKey$36 = ($value$27) => {
    const $before$28 = $model$6;
    const $t$29 = !$before$28.danger;
    const $t$30 = Basics$append($before$28.color, "0");
    const $t$31 = List$push($before$28.classes, { a: "x", b: true });
    const $t$32 = List$push($before$28.styles, { a: "margin", b: "0" });
    const $t$33 = Basics$append($before$28.text, "a");
    const $t$34 = !$before$28.on;
    const $t$35 = Basics$append($before$28.url, "a");
    $before$28.danger = $t$29, $before$28.color = $t$30, $before$28.classes = $t$31, $before$28.styles = $t$32, $before$28.text = $t$33, $before$28.on = $t$34, $before$28.url = $t$35, $before$28;
    Inline$passes($table$10[0]);
  };
  const $dispatch$26 = ($msg$37) => {
    $onKey$36($msg$37);
    return;
  };
  Inline$on($node$7, $dispatch$26, undefined, () => null);
  Inline$first();
  $root$2.append($node$7);
};
export { Attributes$main };
//# sourceMappingURL=Attributes.mjs.map
