import { Inline$root, Inline$own, Inline$when, Inline$text, Inline$entry, Inline$pass, Inline$on, Inline$first } from "./_platform/Inline.mjs";
import { List$push } from "./_core/List.mjs";
const TotalCallBranchOwnership$main = ($id$1) => {
  const $root$2 = Inline$root("root");
  const $init$3 = false;
  let $model$4 = $init$3;
  const $box$6 = $root$2.cloneNode();
  $box$6.innerHTML = "<main><section data-arm=left><p></section><section data-arm=right><p></section><button>Toggle";
  const $node$5 = $box$6.lastChild;
  Inline$own(() => {
    $node$5.remove();
  });
  const $elements$7 = $node$5.querySelectorAll("*");
  const $table$8 = [[[]]];
  Inline$entry(() => {
    let $arm$10;
    let $value$12;
    let $selected$13;
    let $value$16;
    let $value$17;
    let $selected$18;
    let $value$21;
    {
      const $t$9 = [1];
      const $t$11 = $model$4 ? 0 : 1;
      $arm$10 = $t$11;
      $value$12 = $arm$10;
      $selected$13 = !$arm$10;
      if ($selected$13) {
        const $t$14 = List$push($t$9, 2);
        const $t$15 = $t$14.length;
        $value$16 = `${$t$15}`;
      }
      $value$17 = !$arm$10;
      $selected$18 = $arm$10;
      if ($selected$18) {
        const $t$19 = List$push($t$9, 3);
        const $t$20 = $t$19.length;
        $value$21 = `${$t$20}`;
      }
    }
    Inline$when($elements$7[0], $value$12);
    if ($selected$13) {
      Inline$text($elements$7[1], $value$16);
    }
    Inline$when($elements$7[2], $value$17);
    if ($selected$18) {
      Inline$text($elements$7[3], $value$21);
    }
  }, $table$8[0][0]);
  Inline$on($elements$7[4], () => {
    const $value$22 = "Toggle";
    const $before$23 = $model$4;
    $model$4 = !$before$23;
    Inline$pass($table$8[0][0]);
  });
  Inline$first();
  $root$2.append($node$5);
};
export { TotalCallBranchOwnership$main };
//# sourceMappingURL=TotalCallBranchOwnership.mjs.map
