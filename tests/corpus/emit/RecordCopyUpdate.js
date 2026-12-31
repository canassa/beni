import { List$unsafeGet, List$view, List$map } from "./_core/List.mjs";
import { Record$copy } from "./_core/Record.mjs";
const RecordCopyUpdate$Maybe$Nothing = { $: "Nothing", a: null };
const RecordCopyUpdate$tagged = (app$1) => ({ ...app$1, tag: 2 });
const RecordCopyUpdate$named = (app$1, xs$2) => {
  let $t$1;
  if (xs$2.length === 0) {
    $t$1 = 0;
  } else {
    const x$3 = List$unsafeGet(xs$2, 0);
    const rest$4 = List$view(xs$2, 1);
    $t$1 = x$3 + rest$4.length;
  }
  return { ...app$1, count: $t$1, tag: 3 };
};
const RecordCopyUpdate$fresh = (n$1) => ({ count: n$1, name: RecordCopyUpdate$Maybe$Nothing, tag: n$1 * n$1 });
const RecordCopyUpdate$made = (n$1) => ({ ...RecordCopyUpdate$fresh(n$1), tag: 4 });
const RecordCopyUpdate$twice = (app$1) => ({ ...{ ...app$1, tag: 5 }, count: 6 });
const RecordCopyUpdate$alone = (app$1) => ({ ...app$1 });
const RecordCopyUpdate$all = (apps$1) => List$map(apps$1, Record$copy);
export { RecordCopyUpdate$tagged, RecordCopyUpdate$named, RecordCopyUpdate$fresh, RecordCopyUpdate$made, RecordCopyUpdate$twice, RecordCopyUpdate$alone, RecordCopyUpdate$all };
//# sourceMappingURL=RecordCopyUpdate.mjs.map
