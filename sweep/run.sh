set -euo pipefail
# fix397: the fix394 generators, gen-rec, and fixmut3 mutants of the UnreadDebug*, ForRowsAfter* and ShowBodyAfter*
# fixtures, judged by run.mjs (--mode=both), the copying oracle and judge.mjs; internal errors and safe/fast agreement.
G="$BENI_SRC/bench/ownership-sweeps/gen"
P=$RUNNER_TEMP/progs
mkdir -p $P
: > $P/LIST
add() { cat $1/LIST >> $P/LIST; }
for sdm in 8701:4:6 8702:4:6 8101:2:2 8104:4:3 8105:4:5; do IFS=: read s dp m <<< "$sdm"; node $G/gen-sa.mjs $P/sa$s 300 $s $dp $m > /dev/null; add $P/sa$s; done
COMP=1 node $G/gen-sa.mjs $P/sc8201 200 8201 3 3 > /dev/null; add $P/sc8201
SHOWARM=1 node $G/gen-sa.mjs $P/ss8301 200 8301 3 3 > /dev/null; add $P/ss8301
NOSTMT=1 node $G/gen-sa.mjs $P/sn8721 200 8721 4 4 > /dev/null; add $P/sn8721
for sd in 4501:2 4502:3 4503:2 4504:3; do s=${sd%:*}; dp=${sd#*:}; node $G/gen-eager.mjs $P/eg$s 250 $s $dp > /dev/null; add $P/eg$s; done
MAPEACH=1 node $G/gen-eager.mjs $P/egm4505 200 4505 2 > /dev/null; add $P/egm4505
for sd in 5311:4 5312:5; do s=${sd%:*}; dp=${sd#*:}; node $G/gen-mw.mjs $P/mw$s 300 $s $dp > /dev/null; add $P/mw$s; done
for sd in 777:4 778:3; do s=${sd%:*}; dp=${sd#*:}; node sweep/gen-place.mjs $P/pl$s 300 $s $dp > /dev/null; add $P/pl$s; done
for s in 4242 4243; do node $G/gen-nest3.mjs $P/n3$s 300 $s > /dev/null; add $P/n3$s; done
for s in 12345 12346; do node $G/vs3.mjs $P/vs$s 400 $s > /dev/null; add $P/vs$s; done
for s in 3234 3235; do node $G/gen-rec.mjs $P/rc$s 300 $s > /dev/null; add $P/rc$s; done
node sweep/fixmut3.mjs sweep/fx $P/fm > /dev/null; add $P/fm
wc -l < $P/LIST > "$OUT/count.txt"
node "$BENI_SRC/bench/ownership-sweeps/run.mjs" --beni="$BENI_SAFE" \
  --mode=both --jobs="$(nproc)" --tmp="$RUNNER_TEMP/tmp" --shard="$SHARD/$SHARDS" "$P" > /dev/null || true
sed "s#^$RUNNER_TEMP/##" "$P.both.txt" | sort > "$OUT/verdicts.txt"
: > "$OUT/internal.txt"
{ grep -E ' (PLAINFAIL|REFUSED)' "$P.both.txt" || true; } | awk '{print $1}' | while read -r p; do
  pl=node; [ -f "$p/PLATFORM" ] && pl="$BENI_SRC/$(cat $p/PLATFORM)"
  for extra in "" "--release --allow-debug"; do
    o=$(cd "$p" && timeout 120 "$BENI_SAFE" build --no-cache --jobs=1 $extra --platform="$pl" --out="$RUNNER_TEMP/ib" *.beni 2>&1 || true)
    case "$o" in *panic*|*INTERNAL*) echo "INTERNAL${extra:+REL} ${p#$RUNNER_TEMP/} $(echo "$o" | grep -m1 -E 'panic|INTERNAL')" >> "$OUT/internal.txt";; esac
  done
done
if [ -n "${BENI_FAST:-}" ]; then
  : > "$OUT/sf.txt"
  awk '{print $1}' "$P.both.txt" | while read -r p; do
    pl=node; [ -f "$p/PLATFORM" ] && pl="$BENI_SRC/$(cat $p/PLATFORM)"
    a=$(cd "$p" && timeout 120 "$BENI_SAFE" check --no-cache --jobs=1 --platform="$pl" *.beni 2>&1; echo "exit $?")
    b=$(cd "$p" && timeout 120 "$BENI_FAST" check --no-cache --jobs=1 --platform="$pl" *.beni 2>&1; echo "exit $?")
    echo x >> "$OUT/sfcount.txt"
    [ "$a" = "$b" ] || echo "DIFFER ${p#$RUNNER_TEMP/}" >> "$OUT/sf.txt"
  done
fi
( cd "$BENI_SRC" && zig build -Dplatform=tests/platforms/reference -p "$RUNNER_TEMP/toy" > "$OUT/toy.log" 2>&1 ) || { echo TOYFAIL >> "$OUT/toy.log"; exit 0; }
TOY=$( { ls "$RUNNER_TEMP"/toy/bin/beni "$RUNNER_TEMP"/toy/safe/bin/beni 2>/dev/null || true; } | head -1)
node "$BENI_SRC/bench/ownership-sweeps/oracle.mjs" --beni="$BENI_SAFE" --ref="$TOY" \
  --jobs="$(nproc)" --tmp="$RUNNER_TEMP/otmp" "$P" "$P.both.txt" \
  | sed "s#^$RUNNER_TEMP/##" | sort > "$OUT/oracle.txt" || true
node "$BENI_SRC/bench/ownership-sweeps/judge.mjs" "$RUNNER_TEMP/otmp" > "$OUT/judge.txt" 2>&1 || true
