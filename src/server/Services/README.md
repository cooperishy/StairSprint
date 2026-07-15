# Services

Server-side ModuleScripts. Each system gets exactly one Service:

- `MovementService` — the single owner of WalkSpeed/JumpPower/JumpHeight; every other system layers locks/bonuses/multipliers onto it under its own key.
- `RoundService` — lobby countdown, start countdown, teleporting, tracking active players, detecting winners, ending/restarting rounds.
- `StaircaseService` — generating, theming, and cleaning up the staircase each round; finish-line win detection (with a "must have actually climbed" anti-teleport check).
- `RaceProgressService` — live rank/percent/elapsed standings from step touches.
- `RNGEventService` — triggers and resolves random in-race events (gravity, ice, meteors, etc.).
- `PlayerDataService` — loading/saving wins, coins, best times, purchases, cosmetics; answers the client's `ClientReady` handshake with a data snapshot.
- `LeaderboardService` — fills the lobby's Rojo-declared physical leaderboards with names/avatars/values.
- `ShopService` — cosmetic equips + every cosmetic category's world visual (trails, auras, bursts, nameplates), interpreting ShopConfig's visual vocabulary.
- `LuckyRollService` — the cosmetic acquisition system: weighted rarity rolls per category (Basic/Lucky with coins, Premium via Robux), duplicate→coin conversion, Premium Credits.
- `GamepassService` — checks and applies gamepass ownership/effects.
- `RobuxShopService` — Developer Product receipts (idempotent granting) for coin packs / timed boosts / Premium Rolls.
- `DailyRewardService` — one coin reward per 24h with a login streak.
- `SlapHandService` — the Slap Hand troll items: race-scoped Tools built in code, server-authoritative slap validation (range/arc/line-of-sight/cooldown/spawn-protection), capped knockback.
- `AdminService` — UserId-gated chat commands on both chat systems + the Admin Panel's server half (round/event/player/cosmetic management, global broadcasts).

Convention: each Service is a ModuleScript exposing `Init()` (wire up state/remotes) and `Start()` (begin behavior). `init.server.luau` requires every Service once and calls `Init()` then `Start()` on each. Services should call each other through their public functions, not by reaching into each other's internals — this keeps them swappable and testable in isolation.
