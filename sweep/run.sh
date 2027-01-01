set -euo pipefail
# Every generator of bench/ownership-sweeps, the corpus, and this lane's kept-lets.mjs (the same file at
# both commits): one LIST, run.mjs --mode=both on this shard.
R="$(pwd)"
S="$BENI_SRC/bench/ownership-sweeps"
P="$RUNNER_TEMP/progs"
mkdir -p "$P" "$RUNNER_TEMP/tmp"
: > "$P/LIST"
for g in "$S"/*.mjs "$R/sweep/kept-lets.mjs"; do
  n=$(basename "$g" .mjs)
  case "$n" in run|oracle|judge|distinct|diagnostics|normal-form|clock|row-words) continue ;; esac
  [ "$g" = "$S/kept-lets.mjs" ] && continue
  (cd "$BENI_SRC" && node "$g" "$P/$n" > /dev/null) || { echo "generator $n failed" >&2; continue; }
  [ -f "$P/$n/LIST" ] && cat "$P/$n/LIST" >> "$P/LIST"
done
wc -l < "$P/LIST"
cd "$BENI_SRC"
node "$S/run.mjs" --beni="$BENI_SAFE" --mode=both --jobs="$(nproc)" --tmp="$RUNNER_TEMP/tmp" --shard="$SHARD/$SHARDS" "$P"
sed "s#^$P/##" "$P.both.txt" | sort > "$OUT/verdicts.txt"
