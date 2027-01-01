import { Inline$root, Inline$own, Inline$text, Inline$entry, Inline$pass, Inline$on, Inline$first } from "./_platform/Inline.mjs";
const HandlerAtWiring$main = ($id$1) => {
  const $root$2 = Inline$root("root");
  const $init$3 = 0;
  let $model$4 = $init$3;
  const $box$6 = $root$2.cloneNode();
  $box$6.innerHTML = "<main><output></output><button>one</button><button>two";
  const $node$5 = $box$6.lastChild;
  Inline$own(() => {
    $node$5.remove();
  });
  const $elements$7 = $node$5.querySelectorAll("*");
  const $table$8 = [[[]]];
  Inline$entry(() => {
    Inline$text($elements$7[0], `${$model$4}`);
  }, $table$8[0][0]);
  Inline$on($elements$7[1], () => {
    const $value$9 = 1;
    const $before$10 = $model$4;
    $model$4 = $before$10 + $value$9;
    Inline$pass($table$8[0][0]);
  });
  Inline$on($elements$7[2], () => {
    const $value$11 = 2;
    const $before$12 = $model$4;
    $model$4 = $before$12 + $value$11;
    Inline$pass($table$8[0][0]);
  });
  Inline$first();
  $root$2.append($node$5);
};
export { HandlerAtWiring$main };
//# sourceMappingURL=HandlerAtWiring.mjs.map
