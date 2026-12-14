#!/bin/sh
# Run from repository root. Each simulation starts with fresh addon globals.
set -eu
lua_bin=${LUA:-lua}
simulate() {
  "$lua_bin" tools/simulate.lua "$@"
}

"$lua_bin" tests/simulator.lua
"$lua_bin" tests/xp.lua
"$lua_bin" tests/engine_plans.lua
# Keep the Crossroads bind through Silverpine and use it to return.
trace=$(simulate --plan orc-warrior --from 195 --level 14 --steps 1 --travel)
echo "$trace" | grep -q "Silverpine Forest -> The Barrens hearth+ride"
trace=$(simulate --plan orc-rogue --from 2321 --level 57 --steps 5 --travel)
echo "$trace" | grep -q '003 .*pick=2330 obj q=91770'
echo "$trace" | grep -q '004 .*pick=2331 turnin q=91770'
echo "$trace" | grep -q 'Objective overrides=1'
echo "$trace" | grep -q 'map_changes=0 warnings=0'
trace=$(simulate --plan orc-rogue --from 2321 --level 57 --steps 3 --travel --noobjectives)
echo "$trace" | grep -q 'leaving nearby step 2330'
echo "$trace" | grep -q 'Objective overrides=0'
trace=$(simulate --steps 80 --travel --quiet)
echo "$trace" | grep -Eq 'Hub overrides pickups=[1-9][0-9]* handins=[1-9]'
trace=$(simulate --steps 50 --travel --nohub --quiet)
echo "$trace" | grep -q 'Hub overrides pickups=0 handins=0'
trace=$(simulate --steps 1 --travel --quiet)
echo "$trace" | grep -q 'Travel weight=1 same_map=0s cross_map=0s transit=0s other=0s'
trace=$(simulate --steps 10 --travel --legacytravel --quiet)
echo "$trace" | grep -q 'Travel weight=0.35 '
echo "$trace" | awk '/^Trip / { if ($2 != ++n || (n>1 && $3+0>prev)) exit 1; prev=$3+0 } END { if (n!=5) exit 1 }'

trace=$(simulate --to 5 --compare --quiet --splits)
echo "$trace" | grep -q 'Comparison through L5 smart='
echo "$trace" | grep -q 'Reached L5'
trace=$(simulate --level 1 --xp 390 --steps 2 --quiet)
echo "$trace" | grep -q 'level=2 log=0'
echo "$trace" | grep -q 'XP=50 quest=40 kills=0 ambient=10'
if trace=$(simulate --steps 1 --to 10 --quiet); then exit 1; fi
echo "$trace" | grep -q 'Target level 10 not reached'
trace=$(simulate --steps 4 --completed 783 --cap 2)
echo "$trace" | grep -q 'pick=3 accept q=7'
echo "$trace" | grep -q 'result=limit actions=4'
trace=$(simulate --from 141 --steps 5 --level 10 --baseline)
echo "$trace" | grep -q 'quick return 1429 -> 1453 -> 1429'
if trace=$(simulate --from 505 --steps 1); then exit 1; fi
echo "$trace" | grep -q 'unknown destination'
if trace=$(simulate --from 505 --steps 1 --assume --strict); then exit 1; fi
echo "$trace" | grep -q 'result=limit actions=1'
simulate --plan skyborne-hunter --from 67 --steps 12 --easier --quiet
simulate --plan nightelf-druid --level 50 --at 1434,.27,.77 --taxi 18 --spells 18960 --steps 10 --quiet
simulate --plan orc-rogue --from 533 --steps 180 --assume --quiet

count=0
for file in addon/Beeline_Starter_*/Plan.lua; do
  name=${file%/Plan.lua}
  plan=$(printf '%s' "${name#addon/Beeline_Starter_}" | tr _ -)
  trace=$(simulate --plan "$plan" --steps 30 --quiet) || { echo "$trace"; exit 1; }
  echo "$trace" | grep -q 'result=limit actions=30' || { echo "$trace"; exit 1; }
  count=$((count+1))
done
echo "PASS $count starter plans, 30 actions each"
