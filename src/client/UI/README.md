# UI

Presentation-only modules: ScreenGuis, frames, and UI component builders.

- `Theme` — the entire design language: palette, fonts, panel/button styling, modals, headers, tab bars, ScreenGui factory with display-order tiers.
- `Sidebar` — the single left-hand navigation panel: coin display (+ buy button) and every menu button; controllers register callbacks by id.
- `CosmeticCategories` — shared tab/icon definitions for the cosmetic categories (Lucky Rolls + Inventory show identical tabs).
- One Hud module per menu/overlay: `RoundHud`, `PlayerDataHud` (Stats modal), `EventHud`, `LuckyRollHud` (roll menu + case-opening reel animation), `InventoryHud`, `RaceProgressHud`, `SlapHandHud` (Slap Hand cooldown chip), `RobuxShopHud`, `SettingsHud`, `DailyRewardHud`, `AdminHud`.
- `Notifier` (toasts), `Sfx` (UI sound player), `Fx` / `WinnerFx` (world-space particle one-shots).

UI modules should not contain gameplay logic or fire remotes directly — they expose functions like `Show(data)` / `Hide()` / `Update(data)` / `Toggle()` that Controllers call. This split lets the UI be reskinned without touching gameplay behavior.
