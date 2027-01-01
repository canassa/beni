import { Inline$root, Inline$own, Inline$text, Inline$entry, Inline$pass, Inline$on, Inline$first } from "./_platform/Inline.mjs";
const NoConstructorFile$main = ($id$1) => {
  const $root$2 = Inline$root(undefined);
  const $init$3 = 0;
  let $model$4 = $init$3;
  const $box$6 = $root$2.cloneNode();
  $box$6.innerHTML = "<button>";
  const $node$5 = $box$6.lastChild;
  Inline$own(() => {
    $node$5.remove();
  });
  const $table$7 = [[[]]];
  Inline$entry(() => {
    Inline$text($node$5, `${$model$4}`);
  }, $table$7[0][0]);
  Inline$on($node$5, () => {
    const $before$8 = $model$4;
    $model$4 = $before$8 + 1;
    Inline$pass($table$7[0][0]);
  });
  Inline$first();
  $root$2.append($node$5);
};
export { NoConstructorFile$main };
//# sourceMappingURL=NoConstructorFile.mjs.map
