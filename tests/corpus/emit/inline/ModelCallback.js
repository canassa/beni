import { Inline$root, Inline$own, Inline$text, Inline$entry, Inline$pass, Inline$on, Inline$first } from "./_platform/Inline.mjs";
const ModelCallback$main = ($id$1) => {
  const $root$2 = Inline$root(undefined);
  const $init$3 = { n: 0, next: (n$1) => n$1 + 1 };
  let $model$4 = $init$3;
  const $box$6 = $root$2.cloneNode();
  $box$6.innerHTML = "<main><button>add</button><p>";
  const $node$5 = $box$6.lastChild;
  Inline$own(() => {
    $node$5.remove();
  });
  const $elements$7 = $node$5.querySelectorAll("*");
  const $table$8 = [[[]]];
  Inline$entry(() => {
    const $t$9 = $model$4.n;
    Inline$text($elements$7[1], `${$t$9}`);
  }, $table$8[0][0]);
  Inline$on($elements$7[0], () => {
    const $value$10 = "Add";
    const $before$11 = $model$4;
    $before$11.n = $before$11.next($before$11.n), $before$11;
    Inline$pass($table$8[0][0]);
  });
  Inline$first();
  $root$2.append($node$5);
};
export { ModelCallback$main };
//# sourceMappingURL=ModelCallback.mjs.map
