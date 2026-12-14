# Single-quest detours

Horde non-mages pick up Horde Trauma (6623) during the Orgrimmar visit that includes Lumak (6608). The hand-in stays in Arathi Highlands. The edit removes 47 travel instructions across 25 starters and preserves the onward trips to the Barrens. Mages still visit Deino in Orgrimmar, so their pickup stays in place.

Moving Villains of Darrowshire (5181) alongside Heroes of Darrowshire (5168) saved 0.000 hours on human warrior and gnome mage. The Alliance plans remain unchanged.

The baseline is the [zone visit benchmark](zone-visits.md). Two targeted runs of `sh tools/simulator/bench.sh` covered the four pilots and the remaining 23 affected starters. The comparison uses default smart routing, LuaJIT, `--assume --travel --quiet --to 60` and no jitter. Unchanged starters reuse their previous results. Each final plan matched its measured file byte for byte. All runs capped. Times are elapsed seconds divided by 3,600, with differences calculated before rounding.

| Starter | Baseline | Final | Hours saved |
|---|---:|---:|---:|
| dwarf-hunter | 86.985 | 86.985 | 0.000 |
| dwarf-paladin | 86.316 | 86.316 | 0.000 |
| dwarf-priest | 86.843 | 86.843 | 0.000 |
| dwarf-rogue | 87.355 | 87.355 | 0.000 |
| dwarf-shaman | 86.804 | 86.804 | 0.000 |
| dwarf-warrior | 86.864 | 86.864 | 0.000 |
| gnome-mage | 83.718 | 83.718 | 0.000 |
| gnome-priest | 86.869 | 86.869 | 0.000 |
| gnome-rogue | 87.690 | 87.690 | 0.000 |
| gnome-warlock | 89.208 | 89.208 | 0.000 |
| gnome-warrior | 86.985 | 86.985 | 0.000 |
| human-hunter | 86.605 | 86.605 | 0.000 |
| human-mage | 83.061 | 83.061 | 0.000 |
| human-paladin | 86.027 | 86.027 | 0.000 |
| human-priest | 87.005 | 87.005 | 0.000 |
| human-rogue | 86.995 | 86.995 | 0.000 |
| human-warlock | 89.909 | 89.909 | 0.000 |
| human-warrior | 86.257 | 86.257 | 0.000 |
| nightelf-druid | 84.646 | 84.646 | 0.000 |
| nightelf-hunter | 86.430 | 86.430 | 0.000 |
| nightelf-priest | 86.925 | 86.925 | 0.000 |
| nightelf-rogue | 86.989 | 86.989 | 0.000 |
| nightelf-warrior | 86.221 | 86.221 | 0.000 |
| skyborne-druid | 86.234 | 86.234 | 0.000 |
| skyborne-hunter | 87.231 | 87.231 | 0.000 |
| skyborne-mage | 84.001 | 84.001 | 0.000 |
| skyborne-rogue | 87.709 | 87.709 | 0.000 |
| skyborne-warrior | 87.498 | 87.498 | 0.000 |
| **Alliance mean** | 86.621 | 86.621 | 0.000 |
| orc-hunter | 89.866 | 89.848 | 0.018 |
| orc-mage | 84.616 | 84.616 | 0.000 |
| orc-rogue | 89.584 | 89.566 | 0.018 |
| orc-shaman | 91.960 | 91.942 | 0.018 |
| orc-warlock | 91.060 | 91.041 | 0.018 |
| orc-warrior | 89.365 | 89.347 | 0.018 |
| skybornehorde-druid | 87.695 | 87.677 | 0.018 |
| skybornehorde-hunter | 90.389 | 90.371 | 0.018 |
| skybornehorde-rogue | 89.679 | 89.661 | 0.018 |
| skybornehorde-shaman | 90.942 | 90.924 | 0.018 |
| skybornehorde-warrior | 89.725 | 89.707 | 0.018 |
| tauren-druid | 88.775 | 88.757 | 0.018 |
| tauren-hunter | 92.089 | 92.071 | 0.018 |
| tauren-shaman | 92.623 | 92.605 | 0.018 |
| tauren-warrior | 91.414 | 91.396 | 0.018 |
| troll-hunter | 89.866 | 89.848 | 0.018 |
| troll-mage | 85.259 | 85.259 | 0.000 |
| troll-priest | 89.410 | 89.392 | 0.018 |
| troll-rogue | 89.578 | 89.560 | 0.018 |
| troll-shaman | 91.960 | 91.942 | 0.018 |
| troll-warlock | 91.060 | 91.041 | 0.018 |
| troll-warrior | 89.365 | 89.347 | 0.018 |
| undead-mage | 85.894 | 85.894 | 0.000 |
| undead-paladin | 90.584 | 90.565 | 0.018 |
| undead-priest | 89.282 | 89.264 | 0.018 |
| undead-rogue | 89.211 | 89.193 | 0.018 |
| undead-warlock | 90.391 | 90.373 | 0.018 |
| undead-warrior | 90.850 | 90.832 | 0.018 |
| **Horde mean** | 89.732 | 89.716 | 0.016 |
| **Overall mean** | 88.176 | 88.168 | 0.008 |
