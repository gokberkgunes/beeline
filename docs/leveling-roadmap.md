# Beeline leveling roadmap

The goal is a route that feels easy to follow and gets the player to 60 quickly. Hearthstone planning is the current experiment. These are the other ideas to explore, in rough priority order. They are proposals, not measured improvements.

## 1. Finish the local circuit

Before sending the player to another zone, check for nearby unfinished work, ready hand-ins and pickups for the same camp. Postpone low-value deliveries until the next visit when the quest log has room. Investigate short returns to the Plaguelands and the late Horde crossings first.

Track map changes, time spent retracing the last few stops, cross-continent trips for a single quest, and elapsed time to 60. Keep prerequisite order, minimum levels, flight unlocks and the Hyjal switch intact.

## 2. Make frustrating quests easy to avoid

Flag long escorts, contested named enemies, low drop rates, underwater objectives, elite camps, caves with long exits and heavy bag requirements. Show the reason before pickup. Offer nearby alternatives and explain which follow-ups a skip would close.

Start with an audit of the worst outliers. Validate estimates against real completion times and abandoned quests. A slow drop or respawn should show up in the range of observed times as well as the mean.

## 3. Learn from real runs

Offer opt-in local tracking for travel, combat, waiting, deaths, quest completion, rested XP and time spent off route. Let the player inspect and clear the data. Separate time away from the game from active play. Compare the same quest across level ranges, classes and solo or group play before updating estimates.

The simulator currently estimates kills at 22 seconds and adds 25% of quest XP for incidental kills and rest. Use observations to check those assumptions and prioritize missing reward and objective data.

## 4. Fit the route to the class

Test these hypotheses with real runs before assigning class bonuses.

| Class | What to investigate |
|---|---|
| Warrior | Weapon upgrades, enemy level and recovery between pulls |
| Hunter | Outdoor camps, pet travel and uninterrupted pulls |
| Mage | Safe multi-target camps, drinking time and teleports |
| Rogue | Stealth shortcuts and humanoid camps |
| Warlock | Sustained pulling and soloable difficult objectives |
| Priest | Wand upgrades, mana use and downtime |
| Druid | Outdoor mobility and Moonglade travel |
| Paladin | Undead camps and sustained combat |
| Shaman | Weapon upgrades and Ghost Wolf travel |

## 5. Leave room in the quest log

Try a soft target of 15–20 occupied slots during routine play. Delay long carries when the pickup is on a later circuit. Protect chains and efficient deliveries. Tell the player when a carried quest will pay off and which pickup can safely wait.

Measure peak occupancy, time near the cap, blocked pickups and extra trips. Preserve room for spontaneous quests and dungeon preparation.

## 6. Offer optional dungeon runs

Gather dungeon prerequisites along normal visits. When a group is available, show the quests prepared, missing pickups and travel cost. Keep a complete solo route available. After the run, use actual level and completed quests to decide what can be skipped without losing a required unlock.

Test players who decline, leave early, repeat a dungeon or return several levels ahead.

## 7. Adapt to progress and preferences

Reassess at natural breaks such as a hub hand-in or level-up. If the player is ahead, offer to skip low-value chains. If behind, offer nearby work before a long trip. Explain recommendations and avoid changing the destination repeatedly while the player is moving.

Try three preferences on the same routing engine.

- **Balanced** would favor efficient circuits and predictable objectives by default.
- **Speedrun** would prioritize elapsed time and accept worthwhile detours.
- **Relaxed** would favor fewer zone changes, easier fights and less waiting.

## 8. Build a reproducible route planner

Start with the generated starters, QuestieDB prerequisites, zone-route objectives, the travel graph and the simulator. Search small changes such as moving a visit, replacing a chain or changing when to leave a zone. Preserve stable step IDs and keep generated data separate from the tooling under the licenses in NOTICE.

Compare candidates on several jitter seeds and confirm on unseen seeds and other races. Benchmark all 56 starters before shipping. Reject any route that fails to cap. Report the slowest regressions as well as faction means, and run the static, engine and simulator suites.

## Longer-term targets

Treat a mean below 85 hours, travel below 36 hours and fewer than 85 map changes as stretch goals. Keep all 56 starters viable solo. Audit mandatory group content and avoidable crossings before setting more specific targets.
