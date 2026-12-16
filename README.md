# Beeline

*Formerly ForeverRoute. Same addon, new name: the command is `/bee`.*

Leveling routes for WoW Forever, 1 to 60, for all 56 race and class combinations, Alliance and Horde. A step card, an
arrow and map pins tell you what to accept, kill, hand in and train, and how to get to the next zone. Install it and
play: your plan loads by itself, quests you've already done are skipped, and it works at any level.

![The human paladin plan, 1 to 60](docs/img/journey.gif)

## About this fork

This fork works on one thing: **getting you to 60 faster without making the route harder to follow.** Every change is
measured with an offline simulator before it goes into the plans, and kept only if it saves time.

**What's in it**

- **A routing simulator** ([tools/simulator](tools/simulator/README.md)). It plays a character through a built-in plan
  using the addon's own Lua, with the game client stubbed out, and reports hours to 60, travel and XP. A full 1-60 run
  takes about 20 seconds with LuaJIT.
- **Plan tuning scripts** that try a change, simulate it, and write back the winners: quest skips (`prune.lua`,
  `edit-quests.lua`), hearthstone binds (`binds.lua`, `place-binds.lua`) and the order of zone visits
  (`group-visits.lua`, `group-pickups.lua`).
- **Auction house buys**, on by default: a stop at the auctioneer for trade goods your next quests ask for, when it saves
  at least 7 minutes of farming.
- **A local QuestieDB pipeline** ([tools/questie](tools/questie/README.md)) that brings the quest data and the plans'
  quest givers up to a new QuestieDB release.
- **Engine fixes**, each with a regression test in `tests/`.

**Results so far** (simulated, mean over all 56 race and class plans)

| Change | Hours saved | Details |
|---|---:|---|
| Quest skips and additions, merged zone visits | 1.15 | [starter-benchmark.md](tools/simulator/starter-benchmark.md) |
| Hearthstone binds placed for long return trips | 0.28 | [hearthstone-benchmark.md](tools/simulator/hearthstone-benchmark.md) |
| Zone visit moves | 0.03 | [zone-visits.md](tools/simulator/zone-visits.md) |
| Visits grouped by continent (Horde) | 0.02 | [grouped-visits.md](tools/simulator/grouped-visits.md) |

The plans now average about **88.1 hours to 60**: 86.6 for Alliance, 89.7 for Horde. These are simulator numbers, not
live play. The model assumes 22 seconds per kill and adds 25% of quest XP for mobs killed on the way and rested XP.

**Try it** (from the repository root; LuaJIT or Lua 5.4)

```sh
luajit tools/simulate.lua --plan dwarf-shaman --to 60 --assume --quiet --travel   # one plan, 1 to 60
sh tools/simulator/bench.sh                                                      # all 56 plans
sh build-zip.sh                                                                  # an addon zip of these plans
```

What we want to try next: [docs/leveling-roadmap.md](docs/leveling-roadmap.md).

## The card

**The next thing to do, always on screen.** It reads your quest log live, counts kills and loot, ticks steps off as you
play, and fits in hand-ins you finished early when you pass by. Skip a quest or a dungeon and the route keeps up.
The **?** on the card says why it picked a step, and the game's 3D navigation marker shows where to go. A rail down
the card's left side opens your route, Where to?, the side trips and the quest log check, each with its count (the
tab beside it folds it away).

Have [Shortest Path Forever](https://github.com/cjber/shortest-path-forever)? Turn on *Guide with Shortest Path Forever* (Options > Map) and it leads
you to each step with its own routes. It is a separate addon: Beeline doesn't include it, and the option is greyed out
without it.

![The card, step by step](docs/img/card.gif)

## Pick your own zone

**Bored of a zone? Pick another.** "Where to?" (the signpost on the card's rail, or `/bee home`) lists the zones you could go to
now, with the XP each still has for you and the level that gets you to. Pick one and the route takes you there. If a
zone's quests need an earlier part you haven't done, those steps come first when they're close by, and a chain you
carry that's about to turn gray is pointed out before you leave. PLANNED NEXT takes you back to your plan, wherever
you wandered.

![Picking a zone](docs/img/where-to.gif)

## How the plans are made

Routes aren't hand-written. A planner builds them from the quest data and the game's own terrain, and every plan is
played from 1 to 60 by simulated players before it ships - including ones that wander off to other zones.

**It picks the next zone** by planning out every zone that fits your level:

![Choosing the next zone](docs/img/planner-choice.gif)

**It keeps the quests worth doing**, and says why the rest were cut or left for later:

![Picking a zone's quests](docs/img/quest-pick.gif)

**It finds the fastest way there** across one network of roads, boats, the tram, flights, class teleports and the
Skyborne skyship:

![Finding a trip](docs/img/travel.gif)

**Every plan, checked** - hours to 60, no grinding:

![Every plan, checked](docs/img/plans.gif)

## Getting started

Install Beeline from CurseForge or from [Releases](https://github.com/noopz/Beeline/releases) and log in.
The plan for your race and class loads by itself and starts you on the best part of it for your level and where you
are. Open any flight master's map once so the addon knows your flight paths.

| Command | What it does |
|---|---|
| `/bee` | Show or hide the card |
| `/bee list` | The Beeline window on your route (its sidebar has the rest: zones, side trips, log check) |
| `/bee home` | Home base - the zones you could go to now |
| `/bee dungeons` · `/bee class` · `/bee attune` · `/bee items` | Side trips: dungeons, class quests, attunements, special items |
| `/bee skip` · `/bee back` · `/bee undo` | Move through the steps by hand |
| `/bee logcheck` | Quests in your log the route won't use |
| `/bee why` | Why the addon did what it just did |
| `/bee report` | Copy a bug report to paste to us (anonymous) |
| `/bee news` | What changed in recent versions |
| `/bee options` | Settings |

What changed in each release: [CHANGELOG.md](CHANGELOG.md). Something look wrong? `/bee report` and an issue here.

This repository holds the addon and its built-in plans. The original planner and its simulator are private.
The independent [routing simulator](tools/simulator/README.md) runs the addon's Lua decisions offline against the bundled plans.

Beeline by noopz. [CC BY-NC-SA 4.0](LICENSE): share and adapt it with credit, never sell it. The quest data it is
built from is GPL-3.0 (QuestieDB); see [NOTICE](NOTICE). Contributions: [CONTRIBUTING.md](CONTRIBUTING.md).
