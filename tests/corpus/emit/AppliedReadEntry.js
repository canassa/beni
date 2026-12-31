import { deep as _derived$deep } from "./_core/_derived.mjs";
import { Debug$log } from "./_core/Debug.mjs";
import { Ref$make, Ref$stale, Ref$taken } from "./_core/Ref.mjs";
const AppliedReadEntry$Box$$compare = ($m$0, $x, $y, $d = 0) => $d > 400 ? _derived$deep([$m$0, $x.a, $y.a], $d) : $m$0($x.a, $y.a, $d + 1);
const AppliedReadEntry$eq$prim = ($x, $y) => $x === $y;
const AppliedReadEntry$eq = ($m$0) => {
  Debug$log("eq", 0);
  return (x$1, y$2) => {
    const p$3 = x$1.a;
    const q$4 = y$2.a;
    return $m$0(p$3, q$4);
  };
};
const AppliedReadEntry$same = ($m$0, x$1, y$2) => $m$0(x$1, y$2);
let AppliedReadEntry$pick$ev$k0;
let AppliedReadEntry$pick$ev$v;
const AppliedReadEntry$pick = ($m$0) => {
  if ($m$0 !== AppliedReadEntry$pick$ev$k0) {
    AppliedReadEntry$pick$ev$v = { same: (x$1, y$2) => $m$0(x$1, y$2) };
    AppliedReadEntry$pick$ev$k0 = $m$0;
  }
  return AppliedReadEntry$pick$ev$v;
};
const AppliedReadEntry$sameAgain = ($m$0, $p$1, $p$2) => AppliedReadEntry$same($m$0, $p$1, $p$2);
const AppliedReadEntry$nextId = ($m$0) => {
  const r$1 = Ref$make(0);
  return (x$2) => {
    const $t$1 = r$1.a;
    const n$3 = $t$1[0];
    if (n$3 === Ref$taken) {
      Ref$stale(null);
    }
    $t$1[0] = Ref$taken;
    $t$1[0] = n$3 + 1;
    const $t$2 = r$1.a;
    const n$4 = $t$2[0];
    if (n$4 === Ref$taken) {
      Ref$stale(null);
    }
    return n$4;
  };
};
const AppliedReadEntry$reads = () => AppliedReadEntry$nextId(AppliedReadEntry$eq$prim);
const AppliedReadEntry$calls = (x$1) => AppliedReadEntry$nextId(AppliedReadEntry$eq$prim)(x$1);
const AppliedReadEntry$boxes = AppliedReadEntry$eq(AppliedReadEntry$eq$prim)({ $: "Box", a: 1 }, { $: "Box", a: 2 });
export { AppliedReadEntry$Box$$compare, AppliedReadEntry$eq, AppliedReadEntry$same, AppliedReadEntry$pick, AppliedReadEntry$sameAgain, AppliedReadEntry$nextId, AppliedReadEntry$reads, AppliedReadEntry$calls, AppliedReadEntry$boxes };
//# sourceMappingURL=AppliedReadEntry.mjs.map
