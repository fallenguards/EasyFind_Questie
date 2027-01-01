# Changelog

## [1.10.1] - 2027-01-01

- "Abandon Quest" in a quest row's right-click menu, under Questie, now asks in EasyFind's own box, with the game's question and the items you would lose with the quest. Before, the game's popup opened from the extension, and the game could then block what you did in its next popup, like saving a guild note.

## [1.10.0] - 2026-12-31

- A "Route to the turn-ins" button on a list of quests, like `@quest`, when two or more of them are ready to turn in. A click starts one route past the people who take them, up to 12 stops, the nearest first. It needs EasyFind 5.17.0 or later and EasyFind: GPS Navigation Extension.
- A list that EasyFind: ALL THE THINGS Extension could save too now has one "Save as checklist" button instead of two. It needs EasyFind 5.20.0 and EasyFind: ALL THE THINGS Extension 1.3.0.

## [1.9.0] - 2026-12-29

- A "Save as checklist" button above a list of quests, like a zone's quest page or an @quest list, when two or more of its quests are left to do. A click saves them as a checklist in EasyFind: Notes Extension, where each quest ticks itself once you have done it. A zone's quests go to that zone's checklist, any other list to one called Quests to do.
- The button needs EasyFind 5.17.0 or later and EasyFind: Notes Extension. With a Notes older than 1.4.0 the lines are names to tick by hand.

## [1.8.1] - 2026-12-28

- "Reset to default" on the settings page now puts the page's settings back. The button was greyed out before.

## [1.8.0] - 2026-12-25

- A zone with two or more quests has a row of its own, such as "Elwynn Forest quests" when you type "elwynn quests". Click it for the zone's quests by chain, each chain under a heading with every quest after the ones it needs, your log's chains first and the rest under Other quests (EasyFind 5.12.0 or later).
- Add a level range to a quest search, such as "elwynn quests 5-10", to find the quests of those levels (EasyFind 5.17.0 or later).
- Clearing a route yourself also takes away a quest's Target buttons under the GPS arrow once you have arrived or after a reload. Before, they stayed until the objectives were done or another route started. They still stay for the fight when the route ends on its own at the objective (EasyFind: GPS Navigation Extension 1.19.2 or later).

## [1.7.0] - 2026-12-23

- Ctrl on a quest shows its whole chain under Needed first, This quest and Leads to, with every quest a branch needs and every quest it leads to (EasyFind 5.12.0 or later).
- A quest you cannot take yet names the quest it needs first on its row, and hovering it gives Questie's reason, such as "Not available: Reputation too low".
- Quest rows say Daily, Weekly, Raid, Dungeon, PvP, Elite or Repeatable after the level, and those words find them, such as "dailies" or "raid".
- Shift-click on a quest row links the quest in chat for anyone to click, and the row's hint says so. Its rewards moved to Show Rewards in the row's right-click menu, under Questie.

## [1.6.0] - 2026-12-11

- Alt-click one of Questie's icons on the world map for directions to its quest, and its tooltip says so (EasyFind: GPS Navigation Extension 1.16.0).
- The GPS's new Follow the quest you track setting and its Directions to focused quest key lead to each quest's next step from Questie's data, and follow the quest focused in Questie's tracker (EasyFind: GPS Navigation Extension 1.16.0).
- The "!" and "?" on quest rows and at a route's end sit in the middle of their circle instead of off to the right.

## [1.5.0] - 2026-12-09

- A dungeon's page in EasyFind 5.12.0 lists the quests Questie files under that dungeon.
- An objective's creatures show as Target buttons under the GPS arrow (EasyFind: GPS Navigation Extension 1.15.0).
- A wing's quests answer to the wing's name, such as "sm armory quests".
- Quest rows rank below a closer name in EasyFind 5.12.0's search unless you typed theirs.

## [1.4.0] - 2026-12-02

- Ctrl on a quest lists its whole chain, in order.
- Shift on a quest lists its item rewards, as a boss's loot (EasyFind 5.9.0 or later).
- One row per quest name, and quests your character can never take are left out.
- Settings rows line up with the title.

## [1.3.2] - 2026-11-23

- A quest answers to the name of the place it is filed under: "rfk quests" lists Razorfen Kraul's quests, which Questie files under the part of The Barrens named for the dungeon.

## [1.3.1] - 2026-11-18

- Fewer hitches at login: Questie's quests are read into the search in small pieces, letting the game draw in between (EasyFind 5.4.0 or later).

## [1.3.0] - 2026-11-11

- A dungeon's quests answer to the dungeon's name: "deadmines" lists the quests inside it, and the map tab's dungeon preview shows them.
- A quest's tooltip says where its giver and its ender stand: "Starts at Marshal Dughan in Elwynn Forest", "Ends at ...".
- With the GPS extension, the entry in Questie's tracker menu reads EasyFind Directions.

## [1.2.1] - 2026-11-06

- No more brief stutter when you accept a quest or make progress on one.

## [1.2.0] - 2026-11-04

- Questie's tracker hides and shows with EasyFind's Toggle Objective Tracker; needs EasyFind 5.1.0 or later.

## [1.1.0] - 2026-11-03

- A quest's name alone finds it in EasyFind's search; no need to type "quest" or "@quest" first.
- Directions in Questie's own quest tracker menu: right-click a tracked quest and pick Directions (with EasyFind: GPS Navigation Extension).
- Quests the game names alike in one chain say which part they are, such as "The Forging of Quel'Serrar (part 1)" and "(part 2)".
- A quest you are not yet high enough for says the level once: "Needs level 60", no longer "Needs level 60: Level 60".
- No longer requires Questie: with Questie turned off it stays quiet instead of failing to load.
- The quest mark on a map pin sits in a round well, so it no longer gets lost in the map's art.

## [1.0.0] - 2026-10-29

- Search Questie's quests by name from EasyFind's search bar.
- Each result shows the quest's level, zone and quest giver, and whether it's available, in your log or ready to turn in.
- Click a quest for directions to the quest giver, your next objective or the turn-in (with EasyFind: GPS Navigation Extension).
- Hover a quest to see its objectives and your progress.
- `@quest` lists only quests, with your quest log first.
- Filter by quest state and limit the list to your current zone.
- Classic Era, TBC Anniversary, Mists of Pandaria Classic and WoW Forever.
