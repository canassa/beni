set -euo pipefail
# Every generator of bench/ownership-sweeps (and the corpus), one LIST, run.mjs --mode=both on this shard,
# then oracle.mjs over the verdicts it judges.
S="$BENI_SRC/bench/ownership-sweeps"
P="$RUNNER_TEMP/progs"
mkdir -p "$P" "$RUNNER_TEMP/tmp"
: > "$P/LIST"
for g in "$S"/*.mjs; do
  n=$(basename "$g" .mjs)
  case "$n" in run|oracle|judge|distinct|diagnostics|normal-form|clock|row-words) continue ;; esac
  (cd "$BENI_SRC" && node "$g" "$P/$n" > /dev/null) || { echo "generator $n failed" >&2; continue; }
  [ -f "$P/$n/LIST" ] && cat "$P/$n/LIST" >> "$P/LIST"
done
wc -l < "$P/LIST"
cd "$BENI_SRC"
node "$S/run.mjs" --beni="$BENI_SAFE" --mode=both --jobs="$(nproc)" --tmp="$RUNNER_TEMP/tmp" --shard="$SHARD/$SHARDS" "$P"
sed "s#^$P/##" "$P.both.txt" | sort > "$OUT/verdicts.txt"
cp "$P.both.txt.ms" "$OUT/ms.txt" 2>/dev/null || true
node "$S/oracle.mjs" --beni="$BENI_SAFE" --ref="$BENI_REF" --jobs="$(nproc)" --tmp="$RUNNER_TEMP/otmp" "$P" "$P.both.txt" > "$OUT/oracle.txt"
mkdir -p "$OUT/diffs"
find "$RUNNER_TEMP/otmp" -maxdepth 1 -name '*.diff' -exec cp {} "$OUT/diffs/" \; || true
node "$S/judge.mjs" "$RUNNER_TEMP/otmp" > "$OUT/judge.txt" || true
