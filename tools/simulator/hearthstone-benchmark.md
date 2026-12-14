# Hearthstone placement on the 56 starters

## What changed

The routes ask players to set their hearthstone during existing visits so it can cover a long return trip. The live travel planner still chooses the trip based on the current bind and cooldown. The one-hour cooldown, travel costs and XP model are unchanged.

The first experiment used shared rules within each faction. It saved 0.231 hours on average but slowed seven starters, including all three Alliance mages and both Horde druids. The final revision accounts for class travel.

| Route | Shared rules | Final revision |
|---|---|---|
| Alliance | Keep Darkshire through Southshore and Astranaar until Booty Bay. Bind in the Hinterlands earlier. | Keep these changes for non-mages. Mages keep their original early stops and retain Feralas through the Hinterlands visit, with city teleports available for eastern trips. |
| Orc and troll | Bind at the Crossroads before Silverpine instead of binding in Silverpine. | Keep this change for all classes. |
| All Horde | Bind in Gadgetzan during an existing visit for a later return to Kalimdor. | Retain this for classes other than mages and druids. Mages keep Winterspring through the Eastern Plaguelands. Tauren druids bind at Light’s Hope earlier. Skyborne Horde druids bind in Thunder Bluff before Moonglade. |

A short replay illustrates the Crossroads change. With a ready stone, the orc warrior return took 30 seconds by hearth and ride, down from 894 seconds via the crossing. This replay starts mid-route and excludes the earlier inn visit. Use the full runs below for net savings.

```sh
luajit tools/simulate.lua --plan orc-warrior --from 195 --level 14 --steps 1 --travel
```

## Candidate checks

Each entry is simulated hours to 60. The first screen used jitter seed 1 on the original starters with one candidate at a time.

| Candidate | Human warrior | Orc warrior |
|---|---:|---:|
| Baseline | 86.764 | 89.952 |
| Keep Darkshire until Booty Bay | 86.570 | — |
| Also skip the Booty Bay bind | 86.798 | — |
| Bind earlier in the Hinterlands | 86.532 | — |
| Bind at the Crossroads for Silverpine | — | 89.744 |
| Add Gadgetzan | — | 89.834 |
| Reserve the stone for a predicted return to the bound continent | 86.764 | 89.952 |
| Require 20 seconds saved to hearth | 86.735 | 89.929 |
| Require 150 seconds | 86.805 | 89.992 |
| Require 300 seconds | 87.315 | 90.534 |

The reservation rule had no effect here. Raising the threshold delayed both routes. The small gains at 20 seconds on one seed were insufficient evidence to change the live 60-second threshold.

The combined warrior edits were identical in the shared and final revisions. Both warriors improved on each of two held-out jitter seeds.

| Starter | Seed | Baseline | Final |
|---|---:|---:|---:|
| human-warrior | 101 | 86.599 | 86.251 |
| human-warrior | 102 | 86.740 | 86.309 |
| orc-warrior | 101 | 89.938 | 89.608 |
| orc-warrior | 102 | 89.930 | 89.625 |

## Full benchmarks

Each column comes from a separate run of `KEEP=directory sh tools/simulator/bench.sh` with LuaJIT, smart routing, `--assume --quiet --travel --to 60` and no jitter. The baseline uses the starters immediately before these edits. Each time is elapsed seconds divided by 3,600. Savings are baseline minus final, calculated before rounding.

| Starter | Baseline | Shared rules | Final | Hours saved |
|---|---:|---:|---:|---:|
| dwarf-hunter | 87.349 | 86.993 | 86.993 | 0.356 |
| dwarf-paladin | 86.685 | 86.328 | 86.328 | 0.356 |
| dwarf-priest | 87.207 | 86.851 | 86.851 | 0.356 |
| dwarf-rogue | 87.719 | 87.362 | 87.362 | 0.356 |
| dwarf-shaman | 87.168 | 86.812 | 86.812 | 0.356 |
| dwarf-warrior | 87.228 | 86.872 | 86.872 | 0.356 |
| gnome-mage | 84.116 | 84.183 | 83.754 | 0.362 |
| gnome-priest | 87.234 | 86.877 | 86.877 | 0.356 |
| gnome-rogue | 88.054 | 87.698 | 87.698 | 0.356 |
| gnome-warlock | 89.382 | 89.216 | 89.216 | 0.167 |
| gnome-warrior | 87.350 | 86.993 | 86.993 | 0.356 |
| human-hunter | 86.969 | 86.613 | 86.613 | 0.356 |
| human-mage | 83.459 | 83.526 | 83.097 | 0.362 |
| human-paladin | 86.301 | 86.040 | 86.040 | 0.262 |
| human-priest | 87.369 | 87.013 | 87.013 | 0.356 |
| human-rogue | 87.359 | 87.003 | 87.003 | 0.356 |
| human-warlock | 90.083 | 89.917 | 89.917 | 0.167 |
| human-warrior | 86.621 | 86.265 | 86.265 | 0.356 |
| nightelf-druid | 84.993 | 84.674 | 84.674 | 0.318 |
| nightelf-hunter | 86.728 | 86.438 | 86.438 | 0.290 |
| nightelf-priest | 87.223 | 86.933 | 86.933 | 0.290 |
| nightelf-rogue | 87.286 | 86.995 | 86.995 | 0.290 |
| nightelf-warrior | 86.519 | 86.229 | 86.229 | 0.290 |
| skyborne-druid | 86.499 | 86.263 | 86.263 | 0.236 |
| skyborne-hunter | 87.494 | 87.239 | 87.239 | 0.255 |
| skyborne-mage | 84.399 | 84.465 | 84.037 | 0.362 |
| skyborne-rogue | 87.972 | 87.717 | 87.717 | 0.255 |
| skyborne-warrior | 87.761 | 87.506 | 87.506 | 0.255 |
| **Alliance mean** | 86.947 | 86.679 | 86.633 | 0.314 |
| orc-hunter | 90.277 | 89.866 | 89.866 | 0.411 |
| orc-mage | 84.671 | 84.716 | 84.616 | 0.054 |
| orc-rogue | 90.159 | 89.584 | 89.584 | 0.576 |
| orc-shaman | 92.368 | 91.960 | 91.960 | 0.407 |
| orc-warlock | 91.364 | 91.083 | 91.083 | 0.281 |
| orc-warrior | 89.911 | 89.560 | 89.560 | 0.351 |
| skybornehorde-druid | 87.980 | 88.162 | 87.695 | 0.285 |
| skybornehorde-hunter | 90.534 | 90.389 | 90.389 | 0.145 |
| skybornehorde-rogue | 89.824 | 89.679 | 89.679 | 0.145 |
| skybornehorde-shaman | 91.087 | 90.942 | 90.942 | 0.145 |
| skybornehorde-warrior | 90.065 | 89.920 | 89.920 | 0.145 |
| tauren-druid | 88.963 | 89.172 | 88.775 | 0.187 |
| tauren-hunter | 92.234 | 92.089 | 92.089 | 0.145 |
| tauren-shaman | 92.768 | 92.623 | 92.623 | 0.145 |
| tauren-warrior | 91.754 | 91.609 | 91.609 | 0.145 |
| troll-hunter | 90.277 | 89.866 | 89.866 | 0.411 |
| troll-mage | 85.380 | 85.359 | 85.259 | 0.121 |
| troll-priest | 89.774 | 89.410 | 89.410 | 0.365 |
| troll-rogue | 89.932 | 89.578 | 89.578 | 0.353 |
| troll-shaman | 92.368 | 91.960 | 91.960 | 0.407 |
| troll-warlock | 91.364 | 91.083 | 91.083 | 0.281 |
| troll-warrior | 89.911 | 89.560 | 89.560 | 0.351 |
| undead-mage | 85.906 | 85.994 | 85.894 | 0.012 |
| undead-paladin | 90.728 | 90.584 | 90.584 | 0.145 |
| undead-priest | 89.427 | 89.282 | 89.282 | 0.145 |
| undead-rogue | 89.356 | 89.211 | 89.211 | 0.145 |
| undead-warlock | 90.559 | 90.414 | 90.414 | 0.145 |
| undead-warrior | 91.190 | 91.045 | 91.045 | 0.145 |
| **Horde mean** | 90.005 | 89.811 | 89.769 | 0.235 |
| **Overall mean** | 88.476 | 88.245 | 88.201 | 0.275 |

All 56 plans capped in each of the three benchmarks. The class changes saved another 0.044 hours on average over the shared rules. Final savings ranged from 44 seconds for undead mage to 34.5 minutes for orc rogue. Mean travel fell from 40.413 to 40.144 hours. Map changes stayed close to 111 per run, so the benefit here is shorter journeys.

## Verification and limits

- [place-binds.lua](place-binds.lua) applies the final changes to the 56 starter Plan.lua files. It preserves existing step IDs and clears incoming waypoints when the preceding step changes. A second dry run found zero changes.
- `tests/engine_plans.lua` checks the return inn, first hearth leg and cooldown for a human warrior, gnome mage and tauren druid. The check failed on the original human warrior route and passed on the updated starters. The repeated-inn test now uses a tauren druid.
- `tests/simulate.sh` checks the orc warrior crossing. It and `tests/simulator.lua` follow the shifted orc rogue steps. Both LuaJIT and Lua simulator suites passed, along with 12 routing tests, 10 engine tests and validation of 150,612 main-route steps.
- The full benchmark uses one deterministic run per starter per revision. Only two warriors received the additional held-out checks. Small gains, especially for undead mage, may disappear under different timing. Unmapped objectives are assumed complete locally. The model uses 22 seconds per kill and 25% of quest XP for incidental kills and rested XP. Deaths, mob density and item drop variability can change when the stone is available. Live results remain unverified.

Next, test inn placement together with zone visit order, then compare predicted hearth availability with real runs. See the [leveling roadmap](../../docs/leveling-roadmap.md) for other priorities.
