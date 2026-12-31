let ThunkMemoPureOnly$ops$ev$k0;
let ThunkMemoPureOnly$ops$ev$v;
const ThunkMemoPureOnly$ops = ($m$0) => {
  if ($m$0 !== ThunkMemoPureOnly$ops$ev$k0) {
    ThunkMemoPureOnly$ops$ev$v = { same: (x$1, y$2) => $m$0(x$1, y$2) };
    ThunkMemoPureOnly$ops$ev$k0 = $m$0;
  }
  return ThunkMemoPureOnly$ops$ev$v;
};
const ThunkMemoPureOnly$fresh = ($m$0) => $m$0(0);
const ThunkMemoPureOnly$again = ($m$0) => ThunkMemoPureOnly$fresh($m$0);
const ThunkMemoPureOnly$hOf = ($m$0, $p$1) => {
  const t$1 = $m$0(0);
  return ((n$2) => t$1)($p$1);
};
export { ThunkMemoPureOnly$ops, ThunkMemoPureOnly$fresh, ThunkMemoPureOnly$again, ThunkMemoPureOnly$hOf };
//# sourceMappingURL=ThunkMemoPureOnly.mjs.map
