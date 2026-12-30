import { Ref$stale, Ref$taken } from "./_core/Ref.mjs";
import { List$length, List$foldl, List$map } from "./_core/List.mjs";
const RefWith$withValue = (r$1) => {
  const $t$1 = r$1.a;
  const xs$5 = $t$1[0];
  if (xs$5 === Ref$taken) {
    Ref$stale(null);
  }
  const n$2 = xs$5.length;
  const $t$2 = r$1.a;
  const $p$3 = $t$2[0];
  if ($p$3 === Ref$taken) {
    Ref$stale(null);
  }
  const m$3 = List$length($p$3);
  const $t$4 = r$1.a;
  const $p$5 = $t$4[0];
  if ($p$5 === Ref$taken) {
    Ref$stale(null);
  }
  const k$4 = List$foldl($p$5, 0, (acc$7, x$8) => acc$7 + x$8);
  return n$2 + m$3 + k$4;
};
const RefWith$withTail = (r$1) => {
  const $t$1 = r$1.a;
  const xs$2 = $t$1[0];
  if (xs$2 === Ref$taken) {
    Ref$stale(null);
  }
  return xs$2.length;
};
const RefWith$withTailNamed = (r$1) => {
  const $t$1 = r$1.a;
  const $p$2 = $t$1[0];
  if ($p$2 === Ref$taken) {
    Ref$stale(null);
  }
  return List$length($p$2);
};
const RefWith$withDiscarded = (r$1) => {
  const $t$1 = r$1.a;
  const xs$2 = $t$1[0];
  if (xs$2 === Ref$taken) {
    Ref$stale(null);
  }
  const $t$2 = r$1.a;
  const $p$3 = $t$2[0];
  if ($p$3 === Ref$taken) {
    Ref$stale(null);
  }
  List$foldl($p$3, 0, (acc$4, x$5) => acc$4 + x$5);
  return null;
};
const RefWith$updateValue = (r$1) => {
  const $t$1 = r$1.a;
  const xs$3 = $t$1[0];
  if (xs$3 === Ref$taken) {
    Ref$stale(null);
  }
  $t$1[0] = Ref$taken;
  $t$1[0] = List$map(xs$3, (x$4) => x$4 + 1);
  const u$2 = null;
  return u$2;
};
const RefWith$updateTail = (r$1) => {
  const $t$1 = r$1.a;
  const xs$2 = $t$1[0];
  if (xs$2 === Ref$taken) {
    Ref$stale(null);
  }
  $t$1[0] = Ref$taken;
  $t$1[0] = List$map(xs$2, (x$3) => x$3 + 1);
  return null;
};
const RefWith$bump = (xs$1) => List$map(xs$1, (x$2) => x$2 + 3);
const RefWith$updateDiscarded = (r$1) => {
  const $t$1 = r$1.a;
  const xs$2 = $t$1[0];
  if (xs$2 === Ref$taken) {
    Ref$stale(null);
  }
  $t$1[0] = Ref$taken;
  $t$1[0] = List$map(xs$2, (x$3) => x$3 + 1);
  const $t$2 = r$1.a;
  const $p$3 = $t$2[0];
  if ($p$3 === Ref$taken) {
    Ref$stale(null);
  }
  $t$2[0] = Ref$taken;
  $t$2[0] = RefWith$bump($p$3);
  const $t$4 = r$1.a;
  const $p$5 = $t$4[0];
  if ($p$5 === Ref$taken) {
    Ref$stale(null);
  }
  $t$4[0] = Ref$taken;
  $t$4[0] = List$map($p$5, (x$5) => x$5 * 2);
  return null;
};
const RefWith$modifyValue = (r$1) => {
  const $t$1 = r$1.a;
  const xs$3 = $t$1[0];
  if (xs$3 === Ref$taken) {
    Ref$stale(null);
  }
  $t$1[0] = Ref$taken;
  const $t$2 = xs$3.length;
  $t$1[0] = List$map(xs$3, (x$4) => x$4 + 1);
  const n$2 = $t$2;
  return n$2 + 1;
};
const RefWith$modifyTail = (r$1) => {
  const $t$1 = r$1.a;
  const xs$2 = $t$1[0];
  if (xs$2 === Ref$taken) {
    Ref$stale(null);
  }
  $t$1[0] = Ref$taken;
  $t$1[0] = [];
  return xs$2;
};
const RefWith$split = (xs$1) => ({ a: xs$1.length, b: List$map(xs$1, (x$2) => x$2 + 3) });
const RefWith$modifyPair = (r$1) => {
  const $t$1 = r$1.a;
  const xs$2 = $t$1[0];
  if (xs$2 === Ref$taken) {
    Ref$stale(null);
  }
  $t$1[0] = Ref$taken;
  const p$3 = { a: 0, b: xs$2 };
  $t$1[0] = p$3.b;
  const $t$2 = r$1.a;
  const $p$3 = $t$2[0];
  if ($p$3 === Ref$taken) {
    Ref$stale(null);
  }
  $t$2[0] = Ref$taken;
  const $t$4 = RefWith$split($p$3);
  $t$2[0] = $t$4.b;
  return $t$4.a;
};
export { RefWith$withValue, RefWith$withTail, RefWith$withTailNamed, RefWith$withDiscarded, RefWith$updateValue, RefWith$updateTail, RefWith$updateDiscarded, RefWith$modifyValue, RefWith$modifyTail, RefWith$modifyPair };
//# sourceMappingURL=RefWith.mjs.map
