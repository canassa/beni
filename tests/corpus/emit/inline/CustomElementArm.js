import { Inline$root, Inline$imported, Inline$own, Inline$when, Inline$forTemplate, Inline$prop, Inline$text, Inline$forRows, Inline$entry, Inline$pass, Inline$on, Inline$first } from "./_platform/Inline.mjs";
const CustomElementArm$main = ($id$1) => {
  const $root$2 = Inline$root(undefined);
  const $init$3 = 0;
  let $model$4 = $init$3;
  const $box$6 = $root$2.cloneNode();
  $box$6.innerHTML = "<main><my-widget></my-widget><b></b><ul>";
  const $node$5 = Inline$imported($box$6.lastChild);
  Inline$own(() => {
    $node$5.remove();
  });
  const $elements$7 = $node$5.querySelectorAll("*");
  const $table$8 = [[[]]];
  const $template$12 = Inline$forTemplate("<my-row>");
  Inline$entry(() => {
    const $t$9 = [$model$4];
    const $t$11 = $model$4 < 5 ? 0 : 1;
    const $arm$10 = $t$11;
    Inline$when($elements$7[0], $arm$10);
    Inline$when($elements$7[1], !$arm$10);
    Inline$forRows($elements$7[2], null, $t$9, null, () => {
      const $node$13 = Inline$imported($template$12);
      const $row$14 = { n: $node$13 };
      return $row$14;
    }, ($row$15, $item$16, $position$17) => {
      const $t$18 = $item$16 > 2;
      Inline$prop($row$15.n, $t$18, "hidden");
      Inline$text($row$15.n, `${$item$16}`);
    });
    const $t$19 = $model$4 > 2;
    Inline$prop($elements$7[0], $t$19, "hidden");
    Inline$text($elements$7[0], `${$model$4}`);
    Inline$text($elements$7[1], `${$model$4}`);
  }, $table$8[0][0]);
  const $onKey$23 = ($value$21) => {
    const $before$22 = $model$4;
    $model$4 = $before$22 + 1;
    Inline$pass($table$8[0][0]);
  };
  const $dispatch$20 = ($msg$24) => {
    $onKey$23($msg$24);
    return;
  };
  Inline$on($node$5, $dispatch$20, undefined, () => null);
  Inline$first();
  $root$2.append($node$5);
};
export { CustomElementArm$main };
//# sourceMappingURL=CustomElementArm.mjs.map
