#!/usr/bin/env bash
# prof.sh <beni> <workdir> <tag> <reps> <sizes...>: per form, ownership_module ms (min of reps),
# exit code, and the PROF lines of stderr into <workdir>/<tag>-n<form>.txt.
set -u
beni=$1; wd=$2; tag=$3; reps=$4; shift 4
here=$(cd "$(dirname "$0")" && pwd)
for n in "$@"; do
  d=$wd/n$n
  [ -d "$d" ] || node "$here/gen.mjs" "$d" "$n"
  for form in ${FORMS:-result maybe other page arms}; do
    case $form in
      result) cd "$d/result"; tgt=R.beni; plat=node; f=R.beni;;
      maybe) cd "$d/maybe"; tgt=M.beni; plat=node; f=M.beni;;
      other) cd "$d/other"; tgt=C; plat=node; f=Main.beni;;
      page) cd "$d/page"; tgt=P.beni; plat=browser-inline; f=P.beni;;
      arms) cd "$d/arms"; tgt=A.beni; plat=node; f=A.beni;;
    esac
    best=""
    for r in $(seq "$reps"); do
      BENI_PROF=1 timeout 600 "$beni" check --no-cache --jobs=1 --diagnostics=json --self-profile=trace-$tag.json --platform=$plat $tgt > out-$tag.txt 2> err-$tag.txt
      code=$?
      ms=$(node -e '
        const t=JSON.parse(require("fs").readFileSync(process.argv[2],"utf8"));
        const ev=(t.traceEvents||t).filter(e=>e.name==="ownership_module" && JSON.stringify(e.args||{}).includes(process.argv[1]));
        let s=0; for(const e of ev) s+=(e.dur||0); console.log((s/1000).toFixed(1));' "$f" trace-$tag.json 2>/dev/null)
      if [ -z "$best" ] || awk "BEGIN{exit !($ms < $best)}"; then best=$ms; fi
    done
    lim=""; if grep -q 'too_large\|TOO LARGE\|ownership_check_too_large\|units of work' out-$tag.txt err-$tag.txt; then lim=LIMIT; fi
    grep '^P' err-$tag.txt > "$wd/$tag-n$n-$form.txt"
    echo "$tag n=$n $form ms=$best exit=$code $lim"
  done
done
