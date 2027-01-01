import { Inline$root, Inline$own, Inline$text, Inline$entry, Inline$pass, Inline$update, Inline$on, Inline$first } from "./_platform/Inline.mjs";
import { Cmd$none } from "./_platform/_browser-base/Cmd.mjs";
import { Log$annotate, Log$minimum, Log$debug, Log$span, Log$info } from "./_core/Log.mjs";
const LogScopeInUpdate$main = ($id$1) => {
  const $root$2 = Inline$root(undefined);
  const $init$3 = { a: { n: 0 }, b: Cmd$none };
  let $model$4 = $init$3.a;
  const $box$6 = $root$2.cloneNode();
  $box$6.innerHTML = "<main><button id=annotated>annotated</button><button id=spanned>spanned</button><p>";
  const $node$5 = $box$6.lastChild;
  Inline$own(() => {
    $node$5.remove();
  });
  const $elements$7 = $node$5.querySelectorAll("*");
  const $table$8 = [[[]]];
  Inline$entry(() => {
    const $t$9 = $model$4.n;
    Inline$text($elements$7[2], `${$t$9}`);
  }, $table$8[0][0]);
  Inline$on($elements$7[0], () => {
    Inline$update(() => {
      const $before$10 = $model$4;
      $before$10.n = $before$10.n + 1;
      const next$6 = $before$10;
      Log$annotate("request", "p1", () => Log$minimum("Debug", () => {
        Log$debug("in the arm");
        return { a: next$6, b: Cmd$none };
      }));
      Inline$pass($table$8[0][0]);
    });
  });
  Inline$on($elements$7[1], () => {
    Inline$update(() => {
      const $before$11 = $model$4;
      $before$11.n = $before$11.n + 1;
      const next$9 = $before$11;
      Log$span("save", () => {
        Log$info("in a span");
        return { a: next$9, b: Cmd$none };
      });
      Inline$pass($table$8[0][0]);
    });
  });
  Inline$first();
  $root$2.append($node$5);
};
export { LogScopeInUpdate$main };
//# sourceMappingURL=LogScopeInUpdate.mjs.map
