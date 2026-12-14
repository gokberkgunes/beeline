# Grouped visits on all 56 guides

The route keeps consecutive work on the same continent together. All 28 Alliance starters already had this ordering. All 28 Horde starters now use both changes below. They keep their class stops, including the shaman visit to Prate Cloudseer at Freewind Post.

| Horde circuit | Earlier order | Grouped order |
|---|---|---|
| Around 33 | Dustwallow → Swamp of Sorrows → Thousand Needles → Stranglethorn | Dustwallow → Thousand Needles → Swamp of Sorrows → Stranglethorn |
| Around 48 | Tanaris → Riverglades → Feralas → Orgrimmar → Hinterlands | Tanaris → Feralas → Orgrimmar → Riverglades → Hinterlands |

Each circuit replaces three planned changes of continent with one. This counts the destinations in the guide. Actual travel can use a hearthstone, teleport or transit through other maps. The simulator measures elapsed time and does not measure player enjoyment.

## Combined change from the previous guides

The baseline includes the [Orgrimmar pickup edit](single-pickups.md) and the earlier Thousand Needles change for warriors and warlocks. Those eight starters gained only the level-48 reorder in this pass. The other 20 Horde starters gained both changes.

The simulator ran the Horde starters with LuaJIT and `sh tools/simulator/bench.sh` using default smart travel, a one-hour hearth cooldown, no jitter and `--assume`. A targeted four-shaman run included the extra Freewind Post step. Unchanged Alliance plans reuse the last measured times. Each final plan matched its measured copy. Times are hours to 60, with changes calculated from seconds before rounding. Positive changes mean longer runs.

| Starter | Previous | Grouped visits | Change in hours | Change in minutes |
|---|---:|---:|---:|---:|
| dwarf-hunter | 86.985 | 86.985 | +0.000 | +0.00 |
| dwarf-paladin | 86.316 | 86.316 | +0.000 | +0.00 |
| dwarf-priest | 86.843 | 86.843 | +0.000 | +0.00 |
| dwarf-rogue | 87.355 | 87.355 | +0.000 | +0.00 |
| dwarf-shaman | 86.804 | 86.804 | +0.000 | +0.00 |
| dwarf-warrior | 86.864 | 86.864 | +0.000 | +0.00 |
| gnome-mage | 83.718 | 83.718 | +0.000 | +0.00 |
| gnome-priest | 86.869 | 86.869 | +0.000 | +0.00 |
| gnome-rogue | 87.690 | 87.690 | +0.000 | +0.00 |
| gnome-warlock | 89.208 | 89.208 | +0.000 | +0.00 |
| gnome-warrior | 86.985 | 86.985 | +0.000 | +0.00 |
| human-hunter | 86.605 | 86.605 | +0.000 | +0.00 |
| human-mage | 83.061 | 83.061 | +0.000 | +0.00 |
| human-paladin | 86.027 | 86.027 | +0.000 | +0.00 |
| human-priest | 87.005 | 87.005 | +0.000 | +0.00 |
| human-rogue | 86.995 | 86.995 | +0.000 | +0.00 |
| human-warlock | 89.909 | 89.909 | +0.000 | +0.00 |
| human-warrior | 86.257 | 86.257 | +0.000 | +0.00 |
| nightelf-druid | 84.646 | 84.646 | +0.000 | +0.00 |
| nightelf-hunter | 86.430 | 86.430 | +0.000 | +0.00 |
| nightelf-priest | 86.925 | 86.925 | +0.000 | +0.00 |
| nightelf-rogue | 86.989 | 86.989 | +0.000 | +0.00 |
| nightelf-warrior | 86.221 | 86.221 | +0.000 | +0.00 |
| skyborne-druid | 86.234 | 86.234 | +0.000 | +0.00 |
| skyborne-hunter | 87.231 | 87.231 | +0.000 | +0.00 |
| skyborne-mage | 84.001 | 84.001 | +0.000 | +0.00 |
| skyborne-rogue | 87.709 | 87.709 | +0.000 | +0.00 |
| skyborne-warrior | 87.498 | 87.498 | +0.000 | +0.00 |
| **Alliance mean** | 86.621 | 86.621 | +0.000 | +0.00 |
| orc-hunter | 89.848 | 89.761 | -0.087 | -5.23 |
| orc-mage | 84.616 | 84.705 | +0.089 | +5.35 |
| orc-rogue | 89.566 | 89.426 | -0.140 | -8.38 |
| orc-shaman | 91.942 | 91.802 | -0.140 | -8.38 |
| orc-warlock | 91.041 | 91.096 | +0.054 | +3.27 |
| orc-warrior | 89.347 | 89.401 | +0.054 | +3.27 |
| skybornehorde-druid | 87.677 | 87.738 | +0.061 | +3.63 |
| skybornehorde-hunter | 90.371 | 90.284 | -0.087 | -5.23 |
| skybornehorde-rogue | 89.661 | 89.521 | -0.140 | -8.38 |
| skybornehorde-shaman | 90.924 | 90.784 | -0.140 | -8.38 |
| skybornehorde-warrior | 89.707 | 89.761 | +0.054 | +3.25 |
| tauren-druid | 88.757 | 88.822 | +0.065 | +3.90 |
| tauren-hunter | 92.071 | 91.984 | -0.087 | -5.22 |
| tauren-shaman | 92.605 | 92.465 | -0.140 | -8.38 |
| tauren-warrior | 91.396 | 91.450 | +0.054 | +3.25 |
| troll-hunter | 89.848 | 89.761 | -0.087 | -5.23 |
| troll-mage | 85.259 | 85.348 | +0.089 | +5.37 |
| troll-priest | 89.392 | 89.252 | -0.140 | -8.38 |
| troll-rogue | 89.560 | 89.420 | -0.140 | -8.38 |
| troll-shaman | 91.942 | 91.802 | -0.140 | -8.38 |
| troll-warlock | 91.041 | 91.096 | +0.054 | +3.27 |
| troll-warrior | 89.347 | 89.401 | +0.054 | +3.27 |
| undead-mage | 85.894 | 85.983 | +0.089 | +5.35 |
| undead-paladin | 90.565 | 90.426 | -0.140 | -8.38 |
| undead-priest | 89.264 | 89.124 | -0.140 | -8.38 |
| undead-rogue | 89.193 | 89.053 | -0.140 | -8.40 |
| undead-warlock | 90.373 | 90.427 | +0.054 | +3.27 |
| undead-warrior | 90.832 | 90.886 | +0.054 | +3.25 |
| **Horde mean** | 89.716 | 89.678 | -0.038 | -2.27 |
| **Overall mean** | 88.168 | 88.149 | -0.019 | -1.13 |

## Cost of the level-48 reorder alone

The earlier [visit trial](zone-visits.md) measured the Riverglades reorder separately by comparing routes with identical early visits. This comparison predates the Orgrimmar pickup edit. It averaged 4.11 extra minutes across Horde guides. Use the combined comparison above for the change from the immediately preceding guides.

| Horde starter | Earlier order | With Riverglades later | Added minutes |
|---|---:|---:|---:|
| orc-hunter | 89.866 | 89.921 | 3.27 |
| orc-mage | 84.616 | 84.737 | 7.27 |
| orc-rogue | 89.584 | 89.638 | 3.25 |
| orc-shaman | 91.960 | 92.014 | 3.25 |
| orc-warlock | 91.060 | 91.114 | 3.25 |
| orc-warrior | 89.365 | 89.419 | 3.25 |
| skybornehorde-druid | 87.695 | 87.847 | 9.12 |
| skybornehorde-hunter | 90.389 | 90.443 | 3.27 |
| skybornehorde-rogue | 89.679 | 89.733 | 3.25 |
| skybornehorde-shaman | 90.942 | 90.996 | 3.25 |
| skybornehorde-warrior | 89.725 | 89.780 | 3.27 |
| tauren-druid | 88.775 | 88.931 | 9.37 |
| tauren-hunter | 92.089 | 92.143 | 3.25 |
| tauren-shaman | 92.623 | 92.677 | 3.25 |
| tauren-warrior | 91.414 | 91.469 | 3.27 |
| troll-hunter | 89.866 | 89.921 | 3.27 |
| troll-mage | 85.259 | 85.380 | 7.28 |
| troll-priest | 89.410 | 89.464 | 3.27 |
| troll-rogue | 89.578 | 89.632 | 3.25 |
| troll-shaman | 91.960 | 92.014 | 3.25 |
| troll-warlock | 91.060 | 91.114 | 3.25 |
| troll-warrior | 89.365 | 89.419 | 3.25 |
| undead-mage | 85.894 | 86.015 | 7.27 |
| undead-paladin | 90.584 | 90.638 | 3.25 |
| undead-priest | 89.282 | 89.337 | 3.25 |
| undead-rogue | 89.211 | 89.266 | 3.25 |
| undead-warlock | 90.391 | 90.445 | 3.25 |
| undead-warrior | 90.850 | 90.904 | 3.25 |
