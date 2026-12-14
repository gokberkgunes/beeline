#!/bin/sh
# Run every starter plan from level 1 to 60 in parallel and tabulate the result against the
# plan's published hours (meta.hoursTo) and the planner's own step model (see xp.lua).
# Usage, from the repository root: sh tools/simulator/bench.sh [extra simulate.lua options]
# Environment: LUA (default luajit), JOBS (default nproc), PLANS (space-separated keys), KEEP (output dir).
set -eu
lua_bin=${LUA:-luajit}
jobs=${JOBS:-$(nproc 2>/dev/null || echo 4)}
out=$(mktemp -d "${TMPDIR:-/tmp}/beeline-bench.XXXXXX")
# KEEP=dir: keep each plan's full output there (for further analysis)
if [ -n "${KEEP:-}" ]; then mkdir -p "$KEEP"; out=$KEEP; else trap 'rm -rf "$out"' EXIT; fi
if [ -z "${PLANS:-}" ]; then
  PLANS=$(for f in addon/Beeline_Starter_*/Plan.lua; do
    n=${f%/Plan.lua}; printf '%s ' "$(printf '%s' "${n#addon/Beeline_Starter_}" | tr _ -)"
  done)
fi
export lua_bin out
extra="$*"
export extra
# shellcheck disable=SC2086
printf '%s\n' $PLANS | xargs -P "$jobs" -I{} sh -c \
  'for try in 1 2; do
     "$lua_bin" tools/simulate.lua --plan {} --to 60 --assume --quiet --travel $extra >"$out/{}" 2>&1
     code=$?
     grep -q "^result=" "$out/{}" && break
     echo "bench: {} exited $code without a result (try $try)" >&2
   done'
printf '%-24s %-8s %7s %7s %7s %8s %8s %8s %7s %5s\n' plan result sim_h plan_h model_h vs_plan vs_model conv_vs travel_h warn
for plan in $PLANS; do
  awk -v plan="$plan" '
    /^result=/ { for (i=1;i<=NF;i++) { split($i,kv,"="); r[kv[1]]=kv[2] } }
    /^XP=/ { for (i=1;i<=NF;i++) { split($i,kv,"="); r[kv[1]]=kv[2] } }
    /^1-60 plan=/ { split($2,a,"="); ph=a[2]+0; split($6,d,"="); vp=d[2] }
    /^1-60 step_model=/ { split($2,a,"="); mh=a[2]+0; split($6,d,"="); vm=d[2] }
    /^1-60 planner_convention/ { split($6,d,"="); vc=d[2] }
    END {
      printf "%-24s %-8s %7.1f %7.1f %7.1f %8s %8s %8s %7.1f %5s\n", plan, r["result"], r["elapsed"]/3600,
        ph, mh, (vp==""?"-":vp), (vm==""?"-":vm), (vc==""?"-":vc), r["travel"]/3600, r["warnings"]
    }' "$out/$plan"
done | tee "$out/table"
awk 'NR>0 && $2=="capped" { n++; p+=$6; m+=$7; c+=$8 } END {
  if (n) printf "capped %d plans: mean vs_plan %+.1f%%  mean vs_model %+.1f%%  mean conv_vs (flights at 35%%) %+.1f%%\n", n, p/n, m/n, c/n }' "$out/table"
grep -L '^result=capped' "$out"/* 2>/dev/null | grep -v '/table$' | while read -r f; do
  echo "--- $(basename "$f") did not reach 60:"; grep -E '^(STOP|result=)' "$f" | head -3
done
