# Starter routes to level 60

All 56 final starters reached level 60 sooner in the simulator. The mean fell from **89.83 to 88.68 hours**. Savings ranged from 0.27 hours for troll-mage to 1.67 for human-warrior. Mean travel fell from 41.07 to 40.36 hours. The rest of the saving came from work and service time.

## What changed

- **Alliance quests.** Remove pickups 95, 154, 245, 577, 651, 663, 1097, 3377, 5903, 6132, 6141, 7790 and 97420 where present, plus dependent steps. These include long Duskwood chains and a cross-zone Plaguelands errand. Add An Unwelcome Guest (34) on human routes, The Thandol Span (631 and 632) on routes already visiting the bridge for Hearts of the Lost, and In Memoriam (95615) where the zone route supplies it. The last two follow-ups go immediately after their prerequisite hand-ins. The simulator's generic placement could put 95615 before 95613. The human-warrior trace for Excavation Progress Report (298) showed 325 seconds of walking for 338 XP, so it stayed out.
- **Horde quests.** Remove Tabetha's Task (2861), Verifying the Corruption (5156) and River Ends (7790). They require travel for modest rewards. Verifying the Corruption also takes the player near elites. Keep the higher-XP chains that leave more work available near the cap.
- **Alliance visits.** Pick up Malin's Request and Morgan Stern before entering Arathi, preserving class stops. Collect the flight point and both Arathi pickups on the visit from Hillsbrad, eliminating one arrival.
- **Horde visits.** Finish the first Plaguelands visits before crossing to Orgrimmar. Pick up Brother Carlin at Chromie's hand-in of The Annals of Darrowshire. Pick up Taking Back Silithus before the single Silithus visit. Follow Un'Goro with Winterspring and bring the Duke's letter to Light's Hope with the other hand-ins. This removes two flights and two hearth steps per plan.

The editor changed only the main routes in the 56 starter Plan.lua files. It removed 2,516 quest steps and 196 trips, and added 138 quest steps. The planner's published estimates were left in place. No engine, XP model, travel rules or simulator scoring changed.

## How to read the results

Each column is one full `sh tools/simulator/bench.sh` run using LuaJIT, default smart routing, `--assume`, the normal 3,600-second hearth cooldown and no jitter. Baseline used the starting workspace including the QuestieDB 1.1.14 refresh, engine fixes and bind cuts. The intermediate run used the same input with `edit-quests.lua --quests-only`, including removal of empty round trips. Final used the default editor on the starting files. The table uses elapsed seconds divided by 3,600. Savings and means use unrounded times.

All three runs capped 56 of 56. Quest edits saved 1.29 hours for Alliance and 0.08 for Horde. Visit edits then saved another 0.10 and 0.83 respectively. Across both factions the two stages saved 0.685 and 0.465 hours on average.

Quest edits alone slowed skybornehorde-druid, tauren-hunter, troll-mage, undead-mage and undead-priest by 0.003–0.186 hours. The visit changes more than recovered each loss. Gnome-warlock took 0.002 hours longer with the visit change than with quests alone.

| Plan | Baseline | Quest edits | Final with visit edits | Saved |
|---|---:|---:|---:|---:|
| dwarf-hunter | 89.45 | 88.20 | 88.10 | 1.35 |
| dwarf-paladin | 88.30 | 87.41 | 87.31 | 0.99 |
| dwarf-priest | 88.95 | 87.79 | 87.69 | 1.26 |
| dwarf-rogue | 89.62 | 88.33 | 88.23 | 1.39 |
| dwarf-shaman | 88.92 | 87.69 | 87.59 | 1.33 |
| dwarf-warrior | 89.18 | 87.79 | 87.69 | 1.49 |
| gnome-mage | 86.04 | 84.91 | 84.79 | 1.25 |
| gnome-priest | 89.02 | 87.79 | 87.69 | 1.33 |
| gnome-rogue | 90.02 | 88.88 | 88.78 | 1.24 |
| gnome-warlock | 91.00 | 89.58 | 89.58 | 1.43 |
| gnome-warrior | 89.22 | 88.15 | 88.06 | 1.16 |
| human-hunter | 88.54 | 87.06 | 86.96 | 1.58 |
| human-mage | 85.33 | 84.01 | 83.84 | 1.49 |
| human-paladin | 88.24 | 86.78 | 86.68 | 1.56 |
| human-priest | 88.66 | 87.21 | 87.11 | 1.55 |
| human-rogue | 89.20 | 87.87 | 87.77 | 1.43 |
| human-warlock | 91.20 | 89.57 | 89.57 | 1.63 |
| human-warrior | 88.55 | 86.97 | 86.87 | 1.67 |
| nightelf-druid | 87.10 | 85.81 | 85.62 | 1.48 |
| nightelf-hunter | 88.92 | 87.51 | 87.41 | 1.51 |
| nightelf-priest | 88.62 | 87.50 | 87.40 | 1.23 |
| nightelf-rogue | 89.28 | 87.95 | 87.86 | 1.43 |
| nightelf-warrior | 88.53 | 87.34 | 87.24 | 1.28 |
| skyborne-druid | 88.29 | 87.11 | 86.96 | 1.33 |
| skyborne-hunter | 89.15 | 88.12 | 88.03 | 1.12 |
| skyborne-mage | 86.25 | 84.85 | 84.67 | 1.58 |
| skyborne-rogue | 89.72 | 88.39 | 88.29 | 1.42 |
| skyborne-warrior | 89.57 | 88.12 | 88.03 | 1.55 |
| **Alliance mean** | 88.75 | 87.45 | 87.35 | 1.39 |
| orc-hunter | 91.55 | 91.40 | 90.28 | 1.28 |
| orc-mage | 85.13 | 84.98 | 84.67 | 0.46 |
| orc-rogue | 91.34 | 91.25 | 90.16 | 1.18 |
| orc-shaman | 93.23 | 93.11 | 92.37 | 0.87 |
| orc-warlock | 92.34 | 92.25 | 91.50 | 0.83 |
| orc-warrior | 90.97 | 90.85 | 89.91 | 1.06 |
| skybornehorde-druid | 88.63 | 88.74 | 87.98 | 0.65 |
| skybornehorde-hunter | 91.36 | 91.20 | 90.53 | 0.82 |
| skybornehorde-rogue | 90.65 | 90.49 | 89.82 | 0.82 |
| skybornehorde-shaman | 91.95 | 91.83 | 91.09 | 0.86 |
| skybornehorde-warrior | 91.28 | 91.23 | 90.06 | 1.21 |
| tauren-druid | 89.88 | 89.86 | 88.96 | 0.91 |
| tauren-hunter | 93.13 | 93.29 | 92.23 | 0.90 |
| tauren-shaman | 93.64 | 93.51 | 92.77 | 0.87 |
| tauren-warrior | 92.82 | 92.65 | 91.75 | 1.06 |
| troll-hunter | 91.55 | 91.40 | 90.28 | 1.28 |
| troll-mage | 85.65 | 85.66 | 85.38 | 0.27 |
| troll-priest | 90.67 | 90.52 | 89.77 | 0.90 |
| troll-rogue | 91.07 | 90.98 | 89.93 | 1.14 |
| troll-shaman | 93.23 | 93.11 | 92.37 | 0.87 |
| troll-warlock | 92.34 | 92.25 | 91.50 | 0.83 |
| troll-warrior | 90.97 | 90.85 | 89.91 | 1.06 |
| undead-mage | 86.36 | 86.45 | 85.91 | 0.45 |
| undead-paladin | 91.69 | 91.55 | 90.73 | 0.97 |
| undead-priest | 89.98 | 90.17 | 89.43 | 0.56 |
| undead-rogue | 90.17 | 90.10 | 89.36 | 0.81 |
| undead-warlock | 91.80 | 91.70 | 90.31 | 1.49 |
| undead-warrior | 92.09 | 91.95 | 91.19 | 0.90 |
| **Horde mean** | 90.91 | 90.83 | 90.01 | 0.90 |
| **All 56** | 89.83 | 89.14 | 88.68 | 1.15 |

## Seeded checks and rejected variants

Each pair uses the same jitter seeds on both sides. Times are mean hours to 60. A failed run has no time to 60.

- On human-warrior, seeds 1–3 averaged 88.57 before edits. The historical 18 skips and four additions in the simulator README exhausted the route on all three, 25,616 XP short. Keeping only Augustus' Receipt Book of the two disputed quests still left 24,015 XP to earn. Keeping Shizzle's Flyer instead capped at 86.34. Keeping both capped at 86.40. Neither quest unlocks a follow-up in this QuestieDB snapshot. The baseline seed 1 quest report credited Shizzle with 42,085 XP in 2,900 seconds and Augustus with 1,750 in 137 seconds. The final version keeps both, the Stranglethorn hunting chain and other sources of XP to reduce the risk of running out.
- On a conservative human-warrior prototype that still included quest 298, merging the Arathi visits took 87.10 to 87.04 across seeds 1–3. The final table measures the edited files without 298.
- On orc-warrior, `luajit tools/simulator/prune.lua orc-warrior 16 2 8 skip` tested 16 single skips, then combinations, in 65 simulations. The five-skip result (2861, 3801, 5156, 7790, 96145) took 90.95 to 90.28 on seeds 1–2 and 91.06 to 90.37 on 101–102. Skipping Brother Carlin alone cost 0.055 hours. Skipping Terrors From the Deep saved 0.06 alone but took the three-skip set from 90.35 to 91.46.
- On the original orc-warrior quest set, seeds 1–2 averaged 90.95. Combining Silithus and moving the Brother Carlin pickup averaged 90.79. Adding the Winterspring and letter moves averaged 90.16 with Silithus first, or 89.90 with the Plaguelands first.
- A separate five-cut trial (2861, 2681, 7790, 5156, 95260) with the new visits blocked at 59 on orc-warrior on seeds 101–102. Removing The Stones That Bind Us and its follow-ups left a Blasted Lands trip without a destination. The shipped three skips plus visits capped on both seeds for both orc-warrior (91.06 to 89.93) and tauren-druid (89.89 to 88.96). With the search's two extra skips, 3801 and 96145, the same checks averaged 89.90 and 88.90. I kept the two quests because that small additional gain has only been checked on two starters and leaves fewer sources of XP.

## Validation and limits

The main-route editor is in `tools/simulator/edit-quests.lua`. Reapplying it to all 56 outputs produced byte-identical files. The new checks in `tests/plans.lua` cover unique IDs and the affected deliveries and prerequisite order. Positions in `tests/simulator.lua`, `tests/simulate.sh` and `tests/engine_plans.lua` were mapped by ID from the starting workspace. HEAD predates the bind removals and its positions differ. Both Lua and LuaJIT simulator suites passed, including the 56 starter smoke tests. The 12 routing checks, all seven engine regressions and all 150,618 final main-route steps passed. No engine bug fix was needed.

These are simulated times. The model uses 22 seconds per kill and a 25% quest XP allowance for incidental kills and rested XP. Density, deaths and actual drop rates are outside the model. Unmapped objectives can finish locally under `--assume`. Missing reward counts averaged 8.27 before and 8.46 after, and the simulator assigns zero reward to those hand-ins. Warnings averaged 27.95 before and 27.89 after. None of these runs validates live gameplay.

## Next experiments, in priority order

1. Search more Horde visit orders, especially the late trips between Kalimdor and the Eastern Kingdoms. Check class-specific results because teleport access changes the cost of a crossing.
2. Expand the 16-candidate Horde search to additions and larger sets. Check the reserve of available XP near 60 and validate with independent seeds across multiple races.
3. Search new inn locations jointly with visit order under the real one-hour cooldown. Then test short in-zone reorderings where repeated nearby-stop warnings persist.

These are priorities for measurement. No additional saving is included in the table.
