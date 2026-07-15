# Controllers

Client-side ModuleScripts. Each system that needs client-side behavior gets exactly one Controller:

- `RoundController` — reacts to round state changes (status pill, countdown display, race timer, winner banner/celebration).
- `PlayerDataController` — drives the sidebar coin counter and the Stats modal from `PlayerDataUpdated`.
- `EventController` — reacts to RNG events fired from `RNGEventService` (shows the event banner, plays rarity stings).
- `LuckyRollController` — drives the Lucky Roll menu (the cosmetic acquisition flow): roll requests, the reel-animation → UnlockFx reveal handoff, and Premium (Robux) roll purchases/credits.
- `InventoryController` — populates the inventory (owned cosmetics) and fires equip/unequip requests; the TROLL tab doubles as the Slap Hand shop (coin purchase / gamepass prompt).
- `RaceProgressController` — shows live rank/progress while Racing.
- `SlapHandController` — shows/hides the Slap Hand cooldown chip and runs its countdown from the server's `SlapHandCooldown` broadcasts (visual only; the server enforces the cooldown).
- `RobuxShopController` — populates the Robux shop and prompts `MarketplaceService` purchases; wired to the sidebar currency card's "+" button.
- `MusicController` — state-driven background music with crossfades.
- `SettingsController` — owns the player-facing toggles (music/SFX) and persists them.
- `DailyRewardController` — daily reward state/claiming + the sidebar REWARDS badge.

Convention: same `Init()`/`Start()` pattern as server Services. `init.client.luau` requires every Controller once (each phase call isolated with `xpcall`). Controllers own *behavior* (what happens when a remote fires, what a sidebar button does); they hand off rendering to `UI/`, and each registers its menu on the shared `UI/Sidebar` via `Sidebar.RegisterButton`.
