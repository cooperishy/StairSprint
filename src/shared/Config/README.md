# Config

Plain data-only ModuleScripts shared by client and server — no logic, just tunable constant tables:

- Round timings (lobby countdown, start countdown length)
- Staircase themes/layout parameters
- RNG event definitions and their weights/intervals
- The cosmetic library (`ShopConfig`: every item + its rarity + visual vocabulary)
- Cosmetic rarities (`RarityConfig`: colors, labels, duplicate coin refunds)
- Lucky Roll pricing/odds (`LuckyRollConfig`: roll types + rarity weights)
- Gamepass and Developer Product IDs

Keeping tunable values here (instead of scattered as magic numbers in Services/Controllers) means gameplay balance can change without touching logic.
