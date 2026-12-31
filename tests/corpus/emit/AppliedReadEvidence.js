import { deep as _derived$deep } from "./_core/_derived.mjs";
import { Debug$log } from "./_core/Debug.mjs";
import { List$eq } from "./_core/List.mjs";
const AppliedReadEvidence$Box$$compare = ($m$0, $x, $y, $d = 0) => $d > 400 ? _derived$deep([$m$0, $x.a, $y.a], $d) : $m$0($x.a, $y.a, $d + 1);
const AppliedReadEvidence$eq$prim = ($x, $y) => $x === $y;
const AppliedReadEvidence$eq = ($m$0) => {
  Debug$log("eq", 0);
  return (x$1, y$2) => {
    const p$3 = x$1.a;
    const q$4 = y$2.a;
    return $m$0(p$3, q$4);
  };
};
const AppliedReadEvidence$same = ($m$0, x$1, y$2) => $m$0(x$1, y$2);
const AppliedReadEvidence$lists = List$eq(($p$1, $p$2) => AppliedReadEvidence$eq(AppliedReadEvidence$eq$prim)($p$1, $p$2), [{ $: "Box", a: 1 }], [{ $: "Box", a: 1 }]);
const AppliedReadEvidence$sameBoxes = AppliedReadEvidence$same(($p$1, $p$2) => AppliedReadEvidence$eq(AppliedReadEvidence$eq$prim)($p$1, $p$2), { $: "Box", a: 1 }, { $: "Box", a: 1 });
export { AppliedReadEvidence$Box$$compare, AppliedReadEvidence$eq, AppliedReadEvidence$same, AppliedReadEvidence$lists, AppliedReadEvidence$sameBoxes };
//# sourceMappingURL=AppliedReadEvidence.mjs.map
