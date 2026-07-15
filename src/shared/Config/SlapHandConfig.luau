-- Tunable values for the Slap Hand troll-item system. No logic here.
--
-- The three Slap Hands are PERMANENT unlocks that exist as race-scoped
-- Tools: SlapHandService builds them in code (no runtime asset loading),
-- hands the player's equipped one out when a race starts, and removes every
-- copy the moment the race ends. All combat behavior is validated
-- server-side - the client never chooses targets or force values.
--
-- WHERE EACH KIND OF VALUE LIVES (one source of truth each, like the rest
-- of the game):
--   - Combat/tool behavior (cooldowns, knockback, hit range/arc, swing
--     animation, hand visuals)               -> THIS FILE
--   - Shop identity (display name, description, rarity, coin price,
--     which gamepass unlocks it)             -> ShopConfig (Category "Troll")
--   - Gamepass numeric ids for Gold/Rainbow  -> GamepassConfig
--     ("GoldSlapHand" / "RainbowSlapHand" - GamepassId 0 = placeholder)
--   - Sound asset ids                        -> AudioConfig.SERVER_SFX
--     (SlapSwing / SlapImpact / SlapImpactGold / SlapImpactRainbow)
--
-- Item Ids here MUST match the ShopConfig item Ids - they're the shared
-- lookup key across ownership (data.Purchases), the equipped slot
-- (data.Cosmetics.Equipped.Troll), the Inventory UI, and admin grants.

return {
	-- Roblox-owned default R15 "Tool Slash" swing (the classic one-arm tool
	-- swing every Roblox player knows). R6 rigs fall back to the classic
	-- "toolanim" Slash mechanism instead - see SlapHandService.
	SWING_ANIMATION_ID = 522635514,

	-- The hit check runs HIT_DELAY seconds after the swing starts (when the
	-- stick-mounted hand visibly sweeps through the front arc), then keeps
	-- checking for HIT_WINDOW more seconds. One swing hits AT MOST one
	-- player, exactly once.
	HIT_DELAY_SECONDS = 0.2,
	HIT_WINDOW_SECONDS = 0.25,

	-- Root-to-root. Sized to the VISIBLE reach: arm + the ~2.8-stud stick
	-- with the hand on its end + the target's body radius.
	HIT_RANGE_STUDS = 9,
	HIT_ARC_DEGREES = 90, -- full cone width in front of the attacker
	-- Requires a clear straight line between attacker and target (only
	-- CanCollide geometry blocks - you can't slap through steps or walls).
	REQUIRE_LINE_OF_SIGHT = true,

	-- Hard cap on the velocity a slap may apply, whatever the per-item
	-- numbers say - strong enough to knock someone clean off a flight,
	-- never "thousands of studs into the sky".
	MAX_LAUNCH_SPEED = 170,

	-- How long the knockback velocity is HELD on the target (a short-lived
	-- LinearVelocity constraint). Without the hold, the humanoid's ground
	-- friction/balance controller cancels a one-frame velocity set almost
	-- immediately for standing targets - this is what made slaps feel weak.
	-- Velocity-based (not impulse), so heavy and light avatars fly the same.
	KNOCKBACK_HOLD_SECONDS = 0.15,

	-- After an in-race respawn the player can neither slap nor be slapped
	-- for this long.
	SPAWN_PROTECTION_SECONDS = 2,

	ITEMS = {
		{
			Id = "slap_basic", -- ShopConfig item id (shared lookup key)
			ToolName = "BasicSlapHand", -- the Tool instance's name (dedupe/removal key)
			Enabled = true,
			CooldownSeconds = 20,
			KnockbackSpeed = 90, -- horizontal studs/second - enough to clear a step's width
			UpwardSpeed = 28, -- lift so the target actually leaves the step instead of sticking
			SwingSound = "SlapSwing", -- AudioConfig.SERVER_SFX slots
			ImpactSounds = { "SlapImpact" },
			Visual = {
				PalmColor = Color3.fromRGB(245, 245, 248), -- classic white glove
				Material = "SmoothPlastic",
				Stick = { Color = Color3.fromRGB(150, 110, 70), Material = "Wood" }, -- plain wooden shaft
				ImpactColors = { Color3.fromRGB(255, 255, 255) }, -- simple white flash
			},
		},
		{
			Id = "slap_gold",
			ToolName = "GoldSlapHand",
			Enabled = true,
			CooldownSeconds = 12.5,
			KnockbackSpeed = 115,
			UpwardSpeed = 34,
			SwingSound = "SlapSwing",
			ImpactSounds = { "SlapImpact", "SlapImpactGold" }, -- slap + metallic bling accent
			Visual = {
				PalmColor = Color3.fromRGB(255, 200, 40),
				Material = "Metal", -- polished metallic gold
				Stick = {
					Color = Color3.fromRGB(45, 42, 48), -- dark shaft, gold-accented
					Material = "Metal",
					Bands = { Color3.fromRGB(255, 200, 40), Color3.fromRGB(255, 200, 40) },
				},
				Light = { Color = Color3.fromRGB(255, 215, 80), Brightness = 0.8, Range = 7 },
				Sparkle = { Color3.fromRGB(255, 235, 150), Color3.fromRGB(255, 200, 40) },
				ImpactColors = { Color3.fromRGB(255, 235, 150), Color3.fromRGB(255, 190, 30) },
			},
		},
		{
			Id = "slap_rainbow",
			ToolName = "RainbowSlapHand",
			Enabled = true,
			CooldownSeconds = 5,
			KnockbackSpeed = 150,
			UpwardSpeed = 42,
			SwingSound = "SlapSwing",
			ImpactSounds = { "SlapImpact", "SlapImpactRainbow" }, -- slap + magical chime accent
			Visual = {
				-- Each finger takes the next spectrum stop; zero per-frame color
				-- cycling, so the premium look costs nothing at runtime.
				RainbowColors = {
					Color3.fromRGB(255, 70, 70),
					Color3.fromRGB(255, 170, 40),
					Color3.fromRGB(255, 240, 70),
					Color3.fromRGB(70, 230, 100),
					Color3.fromRGB(70, 160, 255),
					Color3.fromRGB(190, 90, 255),
				},
				Material = "Neon",
				Stick = {
					Color = Color3.fromRGB(22, 22, 30), -- near-black premium shaft
					Material = "SmoothPlastic",
					BandMaterial = "Neon",
					-- Rainbow accents climbing the shaft toward the hand.
					Bands = { Color3.fromRGB(255, 70, 70), Color3.fromRGB(255, 240, 70), Color3.fromRGB(70, 160, 255) },
				},
				Trail = true, -- swings paint a short rainbow arc through the air
				Sparkle = true, -- rainbow-sequence sparkle dust
				ImpactColors = "Rainbow", -- full-spectrum impact burst
			},
		},
	},
}
