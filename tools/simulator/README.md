# Offline routing simulator

Run from the repository root with Lua 5.4, Lua 5.5 or LuaJIT. LuaJIT is faster for long runs.
The simulator reads the checked-in starter plans and addon code. Each invocation creates a fresh simulated character in memory. No WoW installation, Questie download or saved variables are needed.

## Compare travel efficiency

Run the same character to a common level with both travel policies.

```sh
luajit tools/simulate.lua --plan human-mage --to 60 --assume --quiet --travel
luajit tools/simulate.lua --plan human-mage --to 60 --assume --quiet --travel --legacytravel
```

The default planner counts every second on flights and boats. The legacy policy counts 35% of those seconds when choosing a route, favoring less active travel. Both runs charge the full time when calculating XP/hour. Quest order can change as a result of different travel choices or hearthstone cooldowns.

The travel report splits total travel in two ways. Same-map and cross-map use the endpoints of each action, even if the route passes through another map. Transit includes flight and boat edges in the travel graph. Other travel includes walking, riding and casts. Each pair adds up to total travel before rounding. The five longest trips show the action number and plan index to investigate in a full trace.

### Compare quest batching

```sh
luajit tools/simulate.lua --plan orc-rogue --to 60 --assume --quiet --travel
luajit tools/simulate.lua --plan orc-rogue --to 60 --assume --quiet --travel --nohub
```

Before recommending a trip or a distant stop, smart routing looks up to 60 steps ahead for pickups and 60 steps in either direction for ready hand-ins. It checks the current map and an 85-yard radius adjusted for terrain. A hand-in can win over a pickup up to 40 yards closer. The solver checks the resulting order against the quest log limit, then reassesses after each action.

The `Hub overrides` line counts actions selected by this extra check. Pickups and hand-ins already selected by the regular solver do not count. The line also shows peak quest log use. Compare total travel, map changes and `leaving nearby` warnings alongside XP/hour. These warnings include objectives as well as pickups and hand-ins.

### Compare objective batching

```sh
luajit tools/simulate.lua --plan orc-rogue --from 2321 --level 57 --steps 12 --travel
luajit tools/simulate.lua --plan orc-rogue --from 2321 --level 57 --steps 12 --travel --noobjectives
```

In this Mount Hyjal replay, watch for Bark Bite before the trip to Winterspring. When the next recommendation is a trip or over 80 yards away, the solver checks up to 60 steps in either direction for active work within a terrain-adjusted 40 yards on the same map. Eligible NPC stops get priority. An objective must match an unfinished quest log line, have no earlier unfinished stage, and be outside a dungeon. The card can also show objectives from other active quests at the same camp across intervening steps.

`Objective overrides` counts individual recommendations changed by this check. Each objective still incurs its own work time and earns its own XP. The simulator does not assume a single kill advances multiple quests. To isolate the effect on XP/hour, compare runs from level 1 to a common target using `--to`. Earlier completions can change which quests the character finishes before the target.

## Benchmark every starter

```sh
sh tools/simulator/bench.sh            # all 56 plans, level 1 to 60, in parallel
PLANS="human-mage orc-rogue" sh tools/simulator/bench.sh --nospells
```

Each row shows simulated hours, the plan's published `meta.hoursTo` (`plan_h`) and the step model (`model_h`). The step model replays the plan in order with the same XP formulas and adds each step's recorded `dt`, which includes the trip into that step. It is the closest target the shipped data can reproduce. `meta.hoursTo` is lower than the step model for most routes, so part of the published XP/hour can't be explained by the step data. Plans that do not reach 60 are listed with their stop line.

## What the published XP/hour measures

A plan's `meta.hoursTo` is the same for every class of a race: it belongs to the race start and faction trunk, before class side trips are added (the plan header says so, and the `meta` block is byte-identical across classes). It also counts flights and boats at 35% of their time, as the planner's travel weight did. The planner's own step data reproduces `meta.hoursTo` to within 1.6% on average across the 56 plans once both are applied: transit at 35%, and the time of steps not shared by every class of the race removed.

A full run therefore prints three comparisons:

- `1-60 plan=`: elapsed time against the published figure. Not like-for-like; it is the honest wall-clock number.
- `1-60 planner_convention`: the same run with flight and boat time counted at 35%, the published figure's own convention. Class side trips are still included.
- `1-60 step_model=`: against the planner's step data for this class, at full time.

`bench.sh` shows all three, as `vs_plan`, `conv_vs` and `vs_model`.

## Find time to save

```sh
luajit tools/simulate.lua --plan human-warrior --to 60 --assume --quiet --quests 40 --order
luajit tools/simulate.lua --plan human-warrior --to 60 --assume --quiet --skip 583,154
```

`--quests N` charges each action's walk and work to its quest, along with the XP it produced, and lists the N quests with the lowest XP/hour. Trips between zones are overhead. A quest with no bundled reward reads 0 XP and is marked `(no reward data)`: it pays in the game. A quest that opens a better follow-up looks poor on its own, so confirm any idea with `--skip IDS`, which presses Skip on those quests (the engine cuts their chains).

`--add IDS` puts quests the main route leaves out back on it. Their steps (pickup, objectives, hand-in, with places and work) come from the plan's own zone routes ("Zone: ..."). They go in together after the main route's stop on the pickup's map that is nearest in level, then in distance, and the live solve orders them from there. A missing prerequisite that a zone route carries comes along. A quest the main route never visits within 5 levels is refused: it would be gray when you got there.

Runs are deterministic, but a route hangs on small time differences: removing one quest moves the rest of the route by a few minutes either way. `--jitter SEED` varies each step's work by up to 5% either way, the same for a seed every run. Compare a change across several seeds (the spread of one plan over seeds is about ±0.1 hours).

### Search the quest set

```sh
luajit tools/simulator/prune.lua human-warrior 100 4 8 both   # candidates, seeds, jobs, skip|add|both
```

`prune.lua` searches for the set of skips and additions that reaches 60 soonest. Each measure is a full 1-60 run averaged over the seeds. It tries every move alone: the candidate skips are the quests that buy the smallest share of a level per hour (their XP against the XP their level needs, so early quests aren't penalised for small rewards), and the candidate additions are every left-out quest `--add` accepts. Then it takes the best singles one at a time, keeping each only when the whole set gets faster by a minute or more and every seed still reaches 60. It undoes any move the set is faster without, and finally checks the set on seeds the search never used. `KEEP=dir` keeps every run's output.

In an earlier version, on human-warrior (4 seeds, 100 skip and 42 add candidates, 1,021 runs) the search found 18 skips and 4 additions that save 2.68 hours (90.13 to 87.45, the same on held-out seeds):

```sh
--skip 95,154,245,577,583,651,663,1097,3377,3449,4503,5544,5903,6132,6141,6164,7790,97420 --add 34,298,632,95615
```

That historical set ran out of quests at 59 on all three retest seeds after the QuestieDB and bind changes. See [the starter benchmark](starter-benchmark.md) for the revised choices and per-plan results.

### Apply quest and visit edits

From the repository root, on the generated starters with the giver and bind updates already applied, run

```sh
luajit tools/simulator/edit-quests.lua --dry addon/Beeline_Starter_*/Plan.lua
luajit tools/simulator/edit-quests.lua addon/Beeline_Starter_*/Plan.lua
luajit tests/plans.lua addon/Beeline_Starter_*/Plan.lua
sh tools/simulator/bench.sh
```

The checked-in starters already contain these edits. For the intermediate measurement use `--quests-only` on a fresh copy of the inputs. The editor does not undo a previous edit. Benchmark each version in a separate working copy or wait for the previous run to finish before editing the files.

The editor removes quest steps and dependent chains, checking all required prerequisites and the remaining alternatives on the route. It copies extra quests from zone routes, assigns fresh main-route IDs and uses the host section and level. It removes obsolete path lines when the previous stop changes. The itinerary edits match the faction trunks by quest and trip boundaries. Existing IDs and the zone routes are preserved. The published hours, section titles and planner timing estimates still describe the original plan. Use simulated elapsed seconds to compare versions.

`--order` re-sequences each stretch of in-zone actions offline (`order.lua`, or-opt) to minimise walking. It keeps each quest's own order, prerequisites and the log cap. The saving it prints is an upper bound on what better ordering within zones could gain.

`--hearth SECONDS` sets the hearthstone cooldown the client would report. The addon assumes an hour until it reads one, which is Forever's cooldown.

## Class training

The addon marks trainer stops done and leaves training to the player. When the plan position passes a trainer stop, the simulator trains: it charges the 40-second service time and teaches the class travel spells the character's level allows. These are mage teleports and Teleport: Moonglade. The walk to the trainer is not modeled. `--nospells` turns this off. Before this, mages never learned their teleports and paid for flights home that the planner prices as a 20-second cast.

## Quest log behaviour

The simulated player follows the quest log check. After each action, it abandons any quest the gray rule takes off the route (`Engine.GrayDrop`: gray, and nothing after it is worth XP). Before this, such quests held log slots for the rest of the run, and undead-rogue ran out of route at 59. `Abandoned gray quests` counts them. `--keepgray` turns this off.

A pickup is checked against the game's rule: the quest data's prerequisites (`State.PrereqsMet`, all of `g`, one of `s`) and exclusive alternatives. `Engine.Available` also requires everything in the plan's `BeelineUnlocks`, which mixes "one of" with "all of", so it would stop pickups the game offers. A stop for an unmet prerequisite names each missing quest, its log state and the engine's status for its plan steps. When the log is full or the route runs out below 60, `LEFT` lines list each quest still held.

## Zone visits

The [single-pickup benchmark](single-pickups.md) covers the subsequent Orgrimmar edit. To reapply it after grouping visits, run `luajit tools/simulator/group-pickups.lua addon/Beeline_Starter_*/Plan.lua`.

See [the current grouped visits](grouped-visits.md) for the route order and time costs, and [the original experiment](zone-visits.md) for editor usage.

## Inn binds

The current starters include the [hearthstone placement changes](hearthstone-benchmark.md). To reproduce them on the previous starters after the bind removals and quest edits, run

```sh
luajit tools/simulator/place-binds.lua --dry addon/Beeline_Starter_*/Plan.lua
luajit tools/simulator/place-binds.lua addon/Beeline_Starter_*/Plan.lua
```

This edits main-route bind steps only, using faction innkeepers from Vendors.lua. The dry run prints the number of bind changes for each starter. Reapplying to the updated starters should report zero.

### Earlier bind removal search

```sh
luajit tools/simulator/binds.lua orc-warrior 4 8      # seeds, jobs
luajit tools/simulator/drop-binds.lua [--dry]         # take the dropped binds off the built-in plans
```

`binds.lua` searches which of a plan's bind steps it is faster without, the same way as `prune.lua`: each bind dropped alone (`--nobind N`, the Nth bind of the main route), then greedily, averaged over seeds and checked on unseen ones. On orc warrior, dropping 10 of 24 binds took 92.51 hours to 91.04 hours; on human warrior, dropping 4 of 19 took 89.15 hours to 88.58 hours. The races of a faction share these binds from about level 22, so `drop-binds.lua` holds the result as rules per faction (innkeeper and the plan's level there) and removes the matching bind steps from every plan: 10 per Horde plan, 4 per Alliance plan. With the engine's bind rule fixed (below) and those binds gone, the plans reach 60 0.46 hours sooner on average (Alliance 0.31, Horde 0.62); gnome mage alone is about 0.2 hours slower.

The engine skipped a bind when you were bound at an inn the plan binds at again later, as if you had gone ahead to that later bind. A character bound at the Crossroads at 30 passed every bind until the plan's last one there at 59, and the orc warrior bound at 4 of its 24 inns. Now a later bind counts only when no earlier bind of the plan is that inn.

## Buying quest items

With the `buyAH` setting (on by default), the engine adds a stop at the auctioneer whenever the route passes an auction house of your side. It lists the trade goods and reagents your next quests ask you to collect (Bear Meat, Murloc Eye, Silk Cloth), up to 6 levels ahead, not counting what you already carry (`Engine.AuctionStops`, `addon/Beeline/AuctionData.lua`). Items you carry count the moment you take the quest, so its collecting steps read done and the farming is saved.

A stop must save at least 7 minutes of the plan's farming time. The detour it may cost grows with what it saves, up to 2,400 yards. A stop you mark done without the items leaves them to farm, and doesn't list them again for an hour.

The simulator's market always has everything (`--noah` turns buying off). The player's bags hold what was bought, and a hand-in uses its items up.

Against the same plans without buying, all 56 still reach 60 and the mean falls 0.20 hours: Alliance 0.40 (20 plans by 0.3 to 0.75 hours), Horde about 0. Horde plans have little worth buying above the 7-minute bar. Three plans are slower: human warlock (+0.51), human priest (+0.26) and undead warlock (+0.25). With a 3-minute bar the Alliance gain was 0.46, but undead rogues bought Silverpine's worg hearts at level 14 and came out 1.5 hours slower on every seed. A level ahead of the plan, the engine passes quests the character outlevels and the later route changes. Gold is not modelled.

## Below the plan's level

When the quests of the zone you are in wait for a level within 2 of yours and the plan's next step is a trip or training meant for more than 2 levels above you, the card holds (`Engine.Compute`, `Engine.levelHold`): it stays on the first quest that waits instead of running through the plan's trips. Before this, a level 4 who skipped five Elwynn Forest quests was sent through every trip of the plan, to Ashenvale, where there is no way in. On a hold the simulated player kills what is around them until they reach the level, at the addon's own pace for the level (`Engine.XpPerSec`), and `Grind to a waiting quest's level` reports the count and the time.

## Smart routing against plan order

```sh
sh tools/simulator/bench.sh --baseline
```

Where both modes reach 60 (34 plans), plan order takes 0.7% longer on average. No plan is more than 0.1% slower with smart routing. With smart routing off, 22 plans, mostly Horde, block or run out. The Mount Hyjal switch (`Ready.Check`) moves the plan position and leaves quests from the skipped part in the log, which nothing in plan order returns to.

## Start with a short trace

```sh
lua tools/simulate.lua --plan dwarf-priest --steps 20 --why
lua tools/simulate.lua --plan skyborne-hunter --from 67 --steps 20 --easier
lua tools/simulate.lua --plan nightelf-druid --level 50 --at 1434,.27,.77 --taxi 18 --spells 18960 --steps 10
```

The third example starts in Booty Bay with a known flight point and a teleport spell. The character has no quest history unless you supply it.

Each trace line shows the action number, current level, occupied quest slots, start and destination, travel modes, estimated travel seconds, plan index, selected index, action and quest. Compare `plan` and `pick` to see when the live solver overrides the next planned step. Use `--why` for the addon's own explanations.

To investigate a quick return to Elwynn Forest, run the same scenario twice.

```sh
lua tools/simulate.lua --from 141 --level 10 --steps 8
lua tools/simulate.lua --from 141 --level 10 --steps 8 --baseline
```

Both runs use the engine's eligibility checks. Baseline turns off smart next-step selection. Compare the actual quests completed before comparing travel totals. A short visit can be intentional, for example to unlock the next quest in a chain.

## Measure XP per hour

```sh
lua tools/simulate.lua --plan human-mage --compare --to 10 --splits --quiet
luajit tools/simulate.lua --plan human-mage --to 60 --assume --quiet
```

The first command runs Beeline's default smart selection and the same character in plan order. They start from fresh copies of the same scenario. The comparison uses the first completed action that reaches the highest level both runs reached. It includes any XP carried into that level. A negative time delta means smart selection arrived sooner. A blocked run still returns a failing exit status, even when a partial comparison is available.

The second command measures a complete run. For a level 1 start at step 1 with zero initial XP, reaching 60 prints the bundled plan's reference rate and the simulated rate. The reference divides the 4,084,700 XP required by the plan's `meta.hoursTo`. This whole-route average varies by race and class. It is a planner estimate and should only be compared to a full run. The simulator never uses this reference to award XP or scale time.

The running rate is XP gained divided by simulated hours, including travel, objective work and service stops. The summary reports the components separately. The trace uses the level at the start of each action. Use `--splits` to see the cumulative rate after each level change.

## Options

| Option | Meaning |
| --- | --- |
| `--plan race-class` | Starter key, default `human-mage`. Replace the underscore between race and class in a starter folder name with a hyphen. |
| `--from N` | Seed the character by applying steps 1 through N−1 of the main route. N is a one-based array index, independent of the generated step ID. The engine can pick a different step. |
| `--steps N` | Maximum completed actions, default 30 or 5,000 with a target level. |
| `--level N` | Override the starting level. Earned XP advances the character normally. |
| `--xp N` | XP already earned within the starting level, default zero. Excluded from measured gains. |
| `--to LEVEL` | Stop upon reaching this level. Missing the target returns a failing exit status. |
| `--compare` | Compare smart selection and plan order. Mutually exclusive with `--baseline`. |
| `--travel` | Show travel costs and the five longest trips, including in quiet mode. |
| `--nohub` | Disable the additional pickup and hand-in check. |
| `--noobjectives` | Disable early objective selection and grouping across intervening stops. |
| `--nospells` | Skip trainer visits, so no class travel spell is learned. |
| `--keepgray` | Keep quests the gray rule drops instead of abandoning them. |
| `--quests N` | List the N quests with the lowest XP/hour. |
| `--skip IDS` | Skip these quests' pickups, as the card's Skip does. |
| `--order` | Report how much walking a better in-zone order could save. |
| `--hearth SECONDS` | Hearthstone cooldown, default 3600. |
| `--add IDS` | Put these left-out quests back on the main route, from the plan's zone routes. Needs a run from step 1. |
| `--noah` | Turn off buying quest items at the auction house (the `buyAH` setting), so the player farms them as the plan says. |
| `--nobind N,N` | Take the main route's Nth bind steps off the plan (counted from 1). |
| `--jitter SEED` | Vary each step's work by up to 5% either way, fixed per seed. |
| `--legacytravel` | Restore the former flight and boat discount for this simulation. |
| `--splits` | Print elapsed hours, cumulative XP/hour and travel hours at each level change. |
| `--at MAP,X,Y` | Override the starting location using a UI map ID and fractional coordinates in 0..1. |
| `--cap N` | Quest log capacity, default 25. |
| `--completed IDS` | Mark these quests complete and remove them from the seeded log. |
| `--log IDS` | Put these quests into the log with fresh objectives. |
| `--taxi IDS` | Add known flight node IDs from `FlightMasters.lua`. |
| `--spells IDS` | Mark these spell IDs known. The travel planner still checks class and level. |
| `--baseline`, `--easier` | Disable smart selection or enable Easier difficulty. |
| `--quiet`, `--why` | Suppress routine action lines or print engine explanations. |
| `--assume` | Allow unmapped objectives to finish locally and unmatched objective lines to be confirmed manually. Each assumption produces a warning. |
| `--strict` | Return a failing exit status for any warning. Blocked runs always fail. |

Use comma-separated positive integers for ID lists. Prefix seeding assumes earlier actions succeeded, including manual steps. It starts with a ready hearthstone if a bind was seeded. Starting midway can therefore differ from reaching that point through live decisions.

## Interpreting the result

- `target` means the requested level below 60 was reached. `limit` means the action budget was reached. `capped` means the character reached the level cap. `exhausted` means the engine considers the route finished below the cap.
- `blocked` includes repeated steps, invalid quest transitions, unavailable travel and missing objective locations. The stop line identifies the decision that could not be executed. A hand-in with unfinished objectives lists their indices and engine statuses.
- Warnings flag returning to a map or using a class teleport again within four actions, and leaving an eligible quest step within 100 walking yards. The nearby check searches 30 steps before and 60 after the selection. These are investigation leads. A warning alone does not establish that the route was inefficient.

## Model and limitations

`world.lua` supplies client APIs and loads the real engine, quest data, travel network and main plan. Map coordinates come from `Nav/Index.lua`. `run.lua` calls `Engine.RefreshInner` synchronously, executes the selected action and refreshes again. Movement jumps to each destination. Travel time uses the graph or walking estimate and excludes routing penalties. The simulator does not replay frame timing, combat, dynamic map markers, bags, quest drops, optional addon integrations or decisions made partway through a journey.

Objective lines are synthesized from the plan. Explicit line numbers take priority. Unnumbered objectives are assigned in route order, so reports involving duplicate labels need confirmation against a real client log. The plan supplies only the initial level when you omit `--level`. Prefix seeding gives no XP credit or partial level progress. Use `--xp` to specify progress from a known character.

`xp.lua` uses the addon's level thresholds and estimates from `Chains.lua` and `Zones.lua`.

- Each hand-in earns its level-adjusted quest reward and Beeline's 25% ambient allowance for incidental kills and rested XP. Fractional bonus XP carries forward. Unknown rewards count as zero and appear in `missing_rewards`. Use `--why` to identify them.
- Kill, slay and collect objectives with recorded work use the nearest whole number of kills at 22 seconds each. Quest level estimates mob level. The addon calculates each kill's value at the current player level. This approximation can overcount noncombat collection and miss kills on other steps.
- Explicit grind steps earn the remaining XP to their threshold at the engine's estimated XP pace. XP beyond level 60 is discarded.
- Action time comes from the recorded work or the solver's service estimate, with a five-second fallback. Travel time is added separately. Cooldowns advance with both. These estimates do not include player downtime or model individual fights.

## Run the checks

```sh
lua tests/routing.lua
lua tests/plans.lua addon/Beeline_Starter_*/Plan.lua
LUA=luajit sh tests/simulate.sh
luajit tools/simulate.lua --plan human-mage --steps 3200 --assume --quiet
luajit tools/simulate.lua --plan orc-rogue --steps 3200 --assume --quiet
```

The shell suite checks quest transitions, warning detection and exit codes, exercises several player scenarios and simulates 30 actions on every starter plan. The long runs explicitly allow assumptions so they can continue past objectives the data cannot locate.
