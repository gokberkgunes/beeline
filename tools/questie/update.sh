#!/bin/sh
# Bring Beeline's quest data and built-in plans up to a QuestieDB release. Run from the repository root:
#   sh tools/questie/update.sh [v1.1.14]     (default: the latest release)
# tools/questie/BASE names the QuestieDB release the data is on now. The update downloads that release and the new
# one (tools/questie/fetch.sh) and applies only what changed between them:
#   - addon/Beeline/QuestData.lua: XP, prerequisites, alternatives, who can take a quest, what it needs, quest items
#     (tools/questie/gen-quest-data.lua; entries Beeline corrected are kept and listed);
#   - addon/Beeline/AuctionData.lua: quest items an auction house sells, and the auctioneers - wholly from the new
#     release, nothing of Beeline's own in it (tools/questie/gen-auction-data.lua);
#   - the built-in plans: givers and hand-ins that moved (tools/questie/refresh-plans.lua).
# Then it records the new release in BASE. Quest order, new quests and objective spots still come from the planner.
# Check the result with the tests and sh tools/simulator/bench.sh before committing.
set -eu
base=$(cat tools/questie/BASE)
old=$(sh tools/questie/fetch.sh "$base" | tail -1)
new=$(sh tools/questie/fetch.sh "${1:-}" | tail -1)
tag=${new#qdb/}
if [ "$tag" = "$base" ]; then echo "update: already on QuestieDB $base"; exit 0; fi
lua_bin=${LUA54:-lua5.4}
command -v "$lua_bin" >/dev/null 2>&1 || lua_bin=lua
echo "== QuestieDB $base -> $tag: quest data"
"$lua_bin" tools/questie/gen-quest-data.lua update "$old" "$new"
echo "== QuestieDB $tag: auction house items and auctioneers"
"$lua_bin" tools/questie/gen-auction-data.lua "$new"
echo "== QuestieDB $base -> $tag: plans"
"$lua_bin" tools/questie/refresh-plans.lua "$old" "$new"
echo "$tag" > tools/questie/BASE
echo "== now on QuestieDB $tag (tools/questie/BASE). Run the tests and sh tools/simulator/bench.sh."
