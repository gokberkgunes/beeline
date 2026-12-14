# Quest data from QuestieDB

Beeline's quest data (`addon/Beeline/QuestData.lua`) and its built-in plans (`addon/Beeline_Starter_*/Plan.lua`) come from [QuestieDB](https://github.com/Questie/QuestieDB)'s Forever data. These tools bring them up to a new QuestieDB release locally, without the private planner.

```sh
sh tools/questie/update.sh            # the latest release
sh tools/questie/update.sh v1.1.15    # a given one
```

Then run the tests and `sh tools/simulator/bench.sh` before committing. All the tools need Lua 5.4 or later (`LUA54=...` to choose one) and `curl`.

## What it does

`tools/questie/BASE` names the QuestieDB release the data is on now. The update downloads that release and the new one, and applies only what QuestieDB changed between them:

- **`QuestData.lua`** (`gen-quest-data.lua update OLD NEW`): XP and quest levels, prerequisites, exclusive alternatives, who can take a quest, profession, spell and reputation needs, and quest items. Beeline's own generator adds corrections to QuestieDB, for example Going Home needs Honored, and profession needs QuestieDB lacks. An entry Beeline corrected is kept, and the update lists it as a conflict to review. An entry Beeline's generator leaves out stays out.
- **Plans** (`refresh-plans.lua OLD NEW`): a pickup or hand-in that stands on one of the old release's spawns of the quest's giver or ender (an NPC or object) moves to that NPC's nearest spawn in the new release on the same map. A step at a spot of its own (the planner's choice, a patrol) is left alone. A step that moves more than about 0.3% of the map loses its walking line (`wp`). The plan's stamp (shown in the route list and `/bee report`) says the givers were refreshed. `GONE` lines list givers the new release no longer has on that map: those steps stay where they were, for you to check.
- **`AuctionData.lua`** (`gen-auction-data.lua NEW`): the quest items an auction house sells, and the auctioneers of each side's cities. It has no corrections of Beeline's own, so it is written whole from the new release. An item counts when a quest asks for it as an objective and QuestieDB files it as a trade good or a reagent (meat, cloth, eyes), and no vendor sells it. The engine puts a stop at the auctioneer for them (`Engine.AuctionStops`).

Finally it writes the new tag to `BASE`.

`fetch.sh TAG` downloads a release into `qdb/TAG/`, which git ignores. It then runs QuestieDB's own `tools/export-forever.lua`, which writes the merged databases (raw data, then corrections, traces and authored fixes). QuestieDB's tooling wants Lua 5.1, and LuaJIT cannot load the Forever NPC table, so it runs on Lua 5.4 with `compat51.lua`.

## How close the rules are

`lua5.4 tools/questie/gen-quest-data.lua check qdb/$(cat tools/questie/BASE)` builds every table from the base release and compares it with `QuestData.lua`. On QuestieDB 1.1.13:

| Table | Same | Other |
|---|---|---|
| `QUEST_XP` | 4,746 | 0 |
| `QUEST_PRE` | 3,184 | 1 (Beeline's correction) |
| `QUEST_EX` | 713 | 1 |
| `QUEST_NEEDS` | 565 | 63 (Beeline's corrections and additions) |
| `QUEST_FOR` | 2,134 | 749 (Beeline infers a faction from the giver where QuestieDB names none, and names fewer quests) |
| `QUEST_ITEMS` | 2,914 | 1,002 (Beeline leaves out more items) |
| `QUEST_ITEMS_HANDED` | 150 | 13 |

The differences don't matter for an update, which changes only what QuestieDB changed.

## Not covered yet

- New quests, quest order and objective spots. These need the planner. Plans keep their quests, and the simulator's `--add` and `prune.lua` show what adding or removing one would do.
- `SIDE_QUESTS`, `ITEM_QUESTS`, `PATROLS`, `CHAINS`, `QUEST_SIDE`, `AREA_NAME`, and the other generated files (`Breadcrumbs.lua`, `DungeonQuests.lua`, `Vendors.lua`, ...). They keep the base release's values.

## Licence

QuestieDB's data is GPL-3.0. Everything generated from it here stays GPL-3.0, like the files `NOTICE` lists. These scripts are Beeline tooling (CC BY-NC-SA 4.0).
