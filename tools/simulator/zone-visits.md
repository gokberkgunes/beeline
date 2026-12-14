# Grouping zone visits by continent

These edits change the order of complete visits. All pickups, objectives, hand-ins, flight paths and class stops stay in the plan. The number of scheduled zone visits stays the same. The aim is to avoid crossing back and forth between continents.

See the [current grouped visits and time costs](grouped-visits.md) for the subsequent Horde expansion. The original trial and results follow.

## Changes kept in the first pass

- **Alliance around level 42** goes from the Badlands to Riverglades and Stormwind, then crosses to Feralas and continues to Tanaris. Previously Feralas came before Riverglades.
- **Horde warriors and warlocks around level 33** finish Thousand Needles after Dustwallow Marsh. They then cross to buy Soothing Spices in the Swamp of Sorrows and continue to Stranglethorn Vale. Previously the spice stop came between two Kalimdor visits. The other Horde classes have a different onward itinerary and were only tested for the later change below.

## Reproduction

Run after the [hearthstone edits](hearthstone-benchmark.md). The editor matches sequences of travel destinations on the main route. It moves each visit with its inbound travel step, replaces outdated travel directions and removes obsolete approach waypoints. Existing step IDs and zone routes stay intact.

```sh
luajit tools/simulator/group-visits.lua --dry addon/Beeline_Starter_*/Plan.lua
luajit tools/simulator/group-visits.lua addon/Beeline_Starter_*/Plan.lua
```

The added checks in `tests/plans.lua` cover delivery order and the relative order of the moved visits. No live routing code or simulator settings changed.

## Measurements

The baseline is the immediately preceding hearthstone benchmark. The addon files and simulator runtime matched that run. The trial used one full `sh tools/simulator/bench.sh` run on a separate copy. It included the changes above and an additional Horde experiment around level 48. That experiment moved Riverglades after Feralas and Orgrimmar, just before the Hinterlands.

For the eight Horde warriors and warlocks, a targeted `bench.sh` run with `PLANS` set to those starters isolated the Thousand Needles change. The final column uses those eight results, the 28 Alliance trial runs and the 20 unchanged Horde baseline runs. Each final Plan.lua was checked byte for byte against its measured copy. All runs used LuaJIT, smart routing, `--assume --quiet --travel --to 60`, the normal hearth cooldown and no jitter. Times are hours to 60 from elapsed seconds. Savings use unrounded baseline and final times.

| Starter | Baseline | Trial | Final | Hours saved | Travel hours saved |
|---|---:|---:|---:|---:|---:|
| dwarf-hunter | 86.993 | 86.985 | 86.985 | 0.008 | 0.008 |
| dwarf-paladin | 86.328 | 86.316 | 86.316 | 0.013 | 0.013 |
| dwarf-priest | 86.851 | 86.843 | 86.843 | 0.008 | 0.008 |
| dwarf-rogue | 87.362 | 87.355 | 87.355 | 0.008 | 0.008 |
| dwarf-shaman | 86.812 | 86.804 | 86.804 | 0.008 | 0.008 |
| dwarf-warrior | 86.872 | 86.864 | 86.864 | 0.008 | 0.008 |
| gnome-mage | 83.754 | 83.718 | 83.718 | 0.036 | 0.036 |
| gnome-priest | 86.877 | 86.869 | 86.869 | 0.008 | 0.008 |
| gnome-rogue | 87.698 | 87.690 | 87.690 | 0.008 | 0.008 |
| gnome-warlock | 89.216 | 89.208 | 89.208 | 0.008 | 0.008 |
| gnome-warrior | 86.993 | 86.985 | 86.985 | 0.008 | 0.008 |
| human-hunter | 86.613 | 86.605 | 86.605 | 0.008 | 0.008 |
| human-mage | 83.097 | 83.061 | 83.061 | 0.036 | 0.036 |
| human-paladin | 86.040 | 86.027 | 86.027 | 0.013 | 0.013 |
| human-priest | 87.013 | 87.005 | 87.005 | 0.008 | 0.008 |
| human-rogue | 87.003 | 86.995 | 86.995 | 0.008 | 0.008 |
| human-warlock | 89.917 | 89.909 | 89.909 | 0.008 | 0.008 |
| human-warrior | 86.265 | 86.257 | 86.257 | 0.008 | 0.008 |
| nightelf-druid | 84.674 | 84.646 | 84.646 | 0.028 | 0.029 |
| nightelf-hunter | 86.438 | 86.430 | 86.430 | 0.008 | 0.008 |
| nightelf-priest | 86.933 | 86.925 | 86.925 | 0.008 | 0.008 |
| nightelf-rogue | 86.995 | 86.989 | 86.989 | 0.006 | 0.007 |
| nightelf-warrior | 86.229 | 86.221 | 86.221 | 0.008 | 0.008 |
| skyborne-druid | 86.263 | 86.234 | 86.234 | 0.030 | 0.030 |
| skyborne-hunter | 87.239 | 87.231 | 87.231 | 0.008 | 0.008 |
| skyborne-mage | 84.037 | 84.001 | 84.001 | 0.036 | 0.036 |
| skyborne-rogue | 87.717 | 87.709 | 87.709 | 0.008 | 0.008 |
| skyborne-warrior | 87.506 | 87.498 | 87.498 | 0.008 | 0.008 |
| **Alliance mean** | 86.633 | 86.621 | 86.621 | 0.013 | 0.013 |
| orc-hunter | 89.866 | 89.921 | 89.866 | 0.000 | 0.000 |
| orc-mage | 84.616 | 84.737 | 84.616 | 0.000 | 0.000 |
| orc-rogue | 89.584 | 89.638 | 89.584 | 0.000 | 0.000 |
| orc-shaman | 91.960 | 92.014 | 91.960 | 0.000 | 0.000 |
| orc-warlock | 91.083 | 91.114 | 91.060 | 0.023 | 0.023 |
| orc-warrior | 89.560 | 89.419 | 89.365 | 0.195 | 0.195 |
| skybornehorde-druid | 87.695 | 87.847 | 87.695 | 0.000 | 0.000 |
| skybornehorde-hunter | 90.389 | 90.443 | 90.389 | 0.000 | 0.000 |
| skybornehorde-rogue | 89.679 | 89.733 | 89.679 | 0.000 | 0.000 |
| skybornehorde-shaman | 90.942 | 90.996 | 90.942 | 0.000 | 0.000 |
| skybornehorde-warrior | 89.920 | 89.780 | 89.725 | 0.195 | 0.195 |
| tauren-druid | 88.775 | 88.931 | 88.775 | 0.000 | 0.000 |
| tauren-hunter | 92.089 | 92.143 | 92.089 | 0.000 | 0.000 |
| tauren-shaman | 92.623 | 92.677 | 92.623 | 0.000 | 0.000 |
| tauren-warrior | 91.609 | 91.469 | 91.414 | 0.195 | 0.195 |
| troll-hunter | 89.866 | 89.921 | 89.866 | 0.000 | 0.000 |
| troll-mage | 85.259 | 85.380 | 85.259 | 0.000 | 0.000 |
| troll-priest | 89.410 | 89.464 | 89.410 | 0.000 | 0.000 |
| troll-rogue | 89.578 | 89.632 | 89.578 | 0.000 | 0.000 |
| troll-shaman | 91.960 | 92.014 | 91.960 | 0.000 | 0.000 |
| troll-warlock | 91.083 | 91.114 | 91.060 | 0.023 | 0.023 |
| troll-warrior | 89.560 | 89.419 | 89.365 | 0.195 | 0.195 |
| undead-mage | 85.894 | 86.015 | 85.894 | 0.000 | 0.000 |
| undead-paladin | 90.584 | 90.638 | 90.584 | 0.000 | 0.000 |
| undead-priest | 89.282 | 89.337 | 89.282 | 0.000 | 0.000 |
| undead-rogue | 89.211 | 89.266 | 89.211 | 0.000 | 0.000 |
| undead-warlock | 90.414 | 90.445 | 90.391 | 0.023 | 0.023 |
| undead-warrior | 91.045 | 90.904 | 90.850 | 0.195 | 0.195 |
| **Horde mean** | 89.769 | 89.800 | 89.732 | 0.037 | 0.037 |
| **Overall mean** | 88.201 | 88.211 | 88.176 | 0.025 | 0.025 |

The first trial cost 0.009 hours on average across all starters. Moving the late Horde Riverglades visit cost 195–562 seconds per Horde plan compared with keeping its original placement, so that move was discarded. The retained early move saved 701–702 seconds for each Horde warrior and 84 seconds for each Horde warlock.

All 56 trial runs and all eight isolated runs reached 60. The final selection improved 36 starters and left 20 unchanged, saving 0.025 hours on average. These are single-run results. The smaller gains in particular may vary with quest timing and hearth availability. No live play or multi-seed validation was performed.
