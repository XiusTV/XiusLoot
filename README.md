## Xius Loot

**Xius Loot** is a modular raid loot distribution, roll tracking, soft reserve, trade timer, and roster management addon for **World of Warcraft: Forever** (`1.60.1`, Interface `16001`), styled natively to match **Xius Core** and the default Blizzard UI.

---

### Requirements

- **[Xius Core](https://www.curseforge.com/wow/addons/xius-core)** (required dependency for shared settings UI, theme styling, secret-value guards, and combat-safe deferral).

---

### Key Features

- **Automated `/roll` Capture & Movable Roll Popup:** Captures MS/OS/SR/Priority/+1/DE rolls with a movable roll popup (`RollPopup.lua`), tie handling, and Master Loot winner selection (`RollTracker.lua`).
- **Soft Reserves, Priority & +1 Tracking:** Built-in zero-dependency `softres.it` JSON, CSV, and plain-text importer (`SoftRes.lua`) with loot-window and bag highlighting, Priority list lookups (`Priority.lua`), and +1 / boosted roll tracking (`PlusOne.lua`).
- **Loot Automation & Hotkeys:** Gathering-safe FastLoot (`FastLoot.lua`), Master Loot auto-distribution rules (`AutoLoot.lua`), per-item Group Loot AutoRoll with BoP confirmation (`AutoRoll.lua`), and modifier-click hotkeys (`Hotkeys.lua`).
- **BoP Trade Timers, Trade Announcements & CSV Loot History:** Tracks 2-hour BoP tradeable items with a WoW Forever `1.60.1` `GameTooltip:SetBagItem` fallback for `C_TooltipInfo.GetBagItem` `ColorMixin` errors (`TradeTimers.lua`), announces completed trades with item/gold/enchant details (`TradeAnnounce.lua`), and exports loot logs to CSV/plain text (`History.lua`).
- **Roster & Raid-Helper Tools:** Imports Raid-Helper rosters, runs throttled auto-invites, and sorts raid groups safely outside combat (`Roster.lua`).
- **WoW Forever `1.60.1` Name Normalization:** Preserves and normalizes Forever's `First Last` / `First-Last` character names consistently across SoftRes, Priority, +1, Roster, and Trade matching (`Core.lua`).
- **Raider & Leader UI Modes:** Clean split between lightweight Raider mode and full Raid Leader controls, with disabled modules unregistering events for zero idle overhead.

---

### Slash Commands

- `/xloot` or `/xiusloot` — Open **Xius Loot** window / configuration.

---

### More from Xius

- **[Xius Core](https://www.curseforge.com/wow/addons/xius-core):** Central configuration hub and QoL suite.
- **[Xius Commerce](https://www.curseforge.com/wow/addons/xius-commerce):** Unified One Bank, Auction House helper, and Guild Professions tracker.
- **[Xius Tooltip](https://www.curseforge.com/wow/addons/xius-tooltip):** Classic unit and item tooltips with GearScore, class borders, and docked bars.
- **[Xius Threat Meter](https://www.curseforge.com/wow/addons/xius-threat-meter):** Lightweight aggro tracking.
- **[Xius XP & Rep Tracker](https://www.curseforge.com/wow/addons/xius-xp-and-reputation-tracker):** Session progress, buff tracking, and buff assignments.
- **[Xius Marks Bar](https://www.curseforge.com/wow/addons/xius-marks-bar):** Compact raid marking and flywheels.
- **[Xius It's Dead](https://www.curseforge.com/wow/addons/xius-its-dead):** DoT lethality, TTK tracker, and nameplates.
- **[Xius Gear Set](https://www.curseforge.com/wow/addons/xius-gear-set):** Quick equipment set manager.
- **[Xius Maps](https://www.curseforge.com/wow/addons/xius-maps):** World map, flight map, and dungeon maps.
- **[Xius LFG](https://www.curseforge.com/wow/addons/xius-lfg):** Group finder and integrated whisper/chat inbox.

---

### License

Licensed under **[Creative Commons Attribution-NonCommercial-ShareAlike 4.0 International (CC BY-NC-SA 4.0)](https://creativecommons.org/licenses/by-nc-sa/4.0/)**.

---

### Links & Support

- **Source Code & Issue Tracker:** [https://github.com/XiusTV/XiusLoot](https://github.com/XiusTV/XiusLoot)
- **Watch Live on Twitch:** [https://www.twitch.tv/xiustv](https://www.twitch.tv/xiustv)

*Note: This addon was developed by Xius with the assistance of AI coding tools to streamline Lua architecture and WoW: Forever compatibility.*
