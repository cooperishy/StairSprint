-- The full cosmetic library. No logic here.
--
-- Cosmetics are NOT bought directly: they drop from Lucky Rolls
-- (LuckyRollService / LuckyRollConfig), are granted by gamepasses
-- (ExclusiveToPass), or are hand-granted from the Admin Panel (Exclusive
-- rarity). Category determines both the equip slot (one item per Category,
-- keyed by PlayerData.Cosmetics.Equipped) and the visual system ShopService
-- applies:
--   Trail         - trail behind the character
--   Aura          - ambient particles around the character
--   JumpEffect    - particle burst under the character on every jump
--   RespawnEffect - particle burst around the character on every (re)spawn
--   VictoryEffect - particle burst at the finish line when you win
--   Title         - text under your name on the custom overhead tag
--   NameColor     - color of your name on the custom overhead tag
--   Troll         - Slap Hands: real race-scoped Tools (SlapHandService),
--                   not a ShopService visual. Never rollable; see the
--                   TROLL ITEMS section at the bottom.
--
-- Every item carries a Rarity (RarityConfig): Common/Rare/Epic/Legendary
-- roll normally, Mythic rolls extremely rarely, Exclusive NEVER rolls
-- (Admin Panel only). Items flagged ExclusiveToPass are also never rolled -
-- they belong to their gamepass (Rainbow set stays Mythic AND pass-only).
--
-- VISUAL VOCABULARY (interpreted by ShopService - all fields optional, so
-- a bare Color still works; higher rarities layer more of these):
--   Color   - primary Color3 (also the UI swatch)
--   Colors  - { Color3, ... } multi-stop spectrum for trails/particles
--             (the UI shows a gradient swatch when present)
--   Rainbow - full-spectrum treatment (the Rainbow Cosmetic Pack)
--   Visual  - per-category detail table:
--     Trail:   Lifetime, LightEmission, Taper (width fades to 0),
--              Core = Color3 (thin bright inner trail), Light = { Color,
--              Brightness, Range } (PointLight riding the character),
--              Sparkle = true|Color3 (drifting shards peeling off the
--              ribbon - the Mythic/Exclusive trail signature)
--     Aura:    Rate, Size, SizeEnd, Speed = {min,max}, Lifetime = {min,max},
--              Rise (Y drift; negative sinks), LightEmission,
--              Twinkle = true|Color3 (white star sparkle layer),
--              Light = { Color, Brightness, Range },
--              Extra = { {Colors=?, Rate=?, Size=?, Speed=?, Lifetime=?,
--                         Rise=?}, ... } additional layered emitters,
--              Sweep = { Period?, Height?, Rate?, Size?, Speed?, Lifetime?,
--                        Colors?, LightEmission? } - a tight jet on a
--                        spinning pivot: orbiting streams / galaxy arms,
--              Halo = { Height?, Rate?, Size?, Speed?, Lifetime?, Colors?,
--                       Rise?, LightEmission? } - a hovering cluster above
--                       the head: crowns, coronas, star rings
--     Jump/Respawn: Count, Size, Speed = {min,max}, Lifetime = {min,max}
--     Victory: Rate, Size, Speed = {min,max}, Lifetime = {min,max}
--   TitleColor / TitleGradient - Title text tint (gradient = classy)
--   Gradient - NameColor multi-stop UIGradient (white text underneath,
--              same trick as Rainbow names)
--
-- On TOP of the per-item Visual, ShopService applies an automatic
-- rarity-tier treatment ladder (RarityConfig.INFO[rarity].Tier):
--   Trails: per-tier GEOMETRY defaults (TRAIL_TIER_DEFAULTS) - ribbon
--     height, tail length, solidity (transparency fade), and glow all climb
--     with rarity, so the silhouette alone says the tier. A Common streak is
--     deliberately short/wispy; a Mythic ribbon is tall, long, and solid.
--     Items only need Lifetime/LightEmission here to deviate from their
--     tier's default.
--   Auras: a presence scale (AURA_TIER_SCALE, 1x Common -> 1.75x Exclusive)
--     multiplies every layer's particle size (and outward reach at 60%) -
--     high tiers occupy visibly more space on the SAME config numbers. Rate
--     never scales: footprint is presence, density is noise.
--   Nameplate: Legendary+ text shimmers, Mythic+ gradients drift / plates
--     grow slightly, draw farther, and trail rarity-colored dust, and
--     Exclusive gets the handcrafted badge look (display font, breathing
--     mint glow, underline, no guillemets). Titles and NameColors need NO
--     config fields for any of that - just the Rarity.

return {
	ITEMS = {
		-- =============================================================
		-- TRAILS
		-- =============================================================
		-- Common: clean single-color streaks.
		{ Id = "trail_blue", Name = "Blue Streak", Category = "Trail", Rarity = "Common", Color = Color3.fromRGB(80, 160, 255) },
		{ Id = "trail_crimson", Name = "Crimson Streak", Category = "Trail", Rarity = "Common", Color = Color3.fromRGB(220, 60, 50) },
		{ Id = "trail_emerald", Name = "Emerald Streak", Category = "Trail", Rarity = "Common", Color = Color3.fromRGB(60, 210, 120) },
		{ Id = "trail_snowfall", Name = "Snowfall Streak", Category = "Trail", Rarity = "Common", Color = Color3.fromRGB(235, 245, 255) },
		{ Id = "trail_sunset", Name = "Sunset Streak", Category = "Trail", Rarity = "Common", Color = Color3.fromRGB(255, 140, 60) },

		-- Rare: two-tone ribbons.
		{ Id = "trail_violet", Name = "Violet Ribbon", Category = "Trail", Rarity = "Rare",
			Color = Color3.fromRGB(170, 90, 255),
			Colors = { Color3.fromRGB(170, 90, 255), Color3.fromRGB(90, 60, 200) } },
		{ Id = "trail_gold", Name = "Gilded Ribbon", Category = "Trail", Rarity = "Rare",
			Color = Color3.fromRGB(255, 215, 0),
			Colors = { Color3.fromRGB(255, 230, 120), Color3.fromRGB(255, 180, 20) } },
		{ Id = "trail_ocean", Name = "Ocean Ribbon", Category = "Trail", Rarity = "Rare",
			Color = Color3.fromRGB(60, 200, 220),
			Colors = { Color3.fromRGB(60, 220, 200), Color3.fromRGB(40, 120, 255) } },
		{ Id = "trail_bubblegum", Name = "Bubblegum Ribbon", Category = "Trail", Rarity = "Rare",
			Color = Color3.fromRGB(255, 120, 200),
			Colors = { Color3.fromRGB(255, 150, 220), Color3.fromRGB(255, 240, 250) } },

		-- Epic: layered cores and tapers - clearly "more" than Rare.
		{ Id = "trail_toxic", Name = "Toxic Wake", Category = "Trail", Rarity = "Epic",
			Color = Color3.fromRGB(130, 255, 60),
			Colors = { Color3.fromRGB(130, 255, 60), Color3.fromRGB(30, 160, 60) },
			Visual = { Lifetime = 1.2, Core = Color3.fromRGB(230, 255, 190), Taper = true } },
		{ Id = "trail_inferno", Name = "Inferno Wake", Category = "Trail", Rarity = "Epic",
			Color = Color3.fromRGB(255, 110, 30),
			Colors = { Color3.fromRGB(255, 240, 120), Color3.fromRGB(255, 120, 30), Color3.fromRGB(200, 40, 20) },
			Visual = { Lifetime = 1.1, Core = Color3.fromRGB(255, 250, 200), Taper = true, LightEmission = 0.9 } },
		{ Id = "trail_glacier", Name = "Glacier Wake", Category = "Trail", Rarity = "Epic",
			Color = Color3.fromRGB(170, 225, 255),
			Colors = { Color3.fromRGB(240, 250, 255), Color3.fromRGB(120, 200, 255) },
			Visual = { Lifetime = 1.4, Core = Color3.fromRGB(255, 255, 255), Taper = true } },
		{ Id = "trail_shadow", Name = "Shadow Wake", Category = "Trail", Rarity = "Epic",
			Color = Color3.fromRGB(90, 60, 140),
			Colors = { Color3.fromRGB(30, 20, 50), Color3.fromRGB(110, 70, 190) },
			Visual = { Lifetime = 1.5, Taper = true, LightEmission = 0.2 } },

		-- Legendary: long, glowing, light-casting.
		{ Id = "trail_comet", Name = "Comet Tail", Category = "Trail", Rarity = "Legendary",
			Color = Color3.fromRGB(120, 200, 255),
			Colors = { Color3.fromRGB(255, 255, 255), Color3.fromRGB(120, 200, 255), Color3.fromRGB(50, 90, 220) },
			Visual = { Lifetime = 2, Core = Color3.fromRGB(255, 255, 255), Taper = true, LightEmission = 1,
				Light = { Color = Color3.fromRGB(140, 200, 255), Brightness = 1.4, Range = 10 } } },
		{ Id = "trail_dragonfire", Name = "Dragonfire Tail", Category = "Trail", Rarity = "Legendary",
			Color = Color3.fromRGB(255, 90, 30),
			Colors = { Color3.fromRGB(255, 250, 160), Color3.fromRGB(255, 150, 30), Color3.fromRGB(180, 30, 30) },
			Visual = { Lifetime = 1.7, Core = Color3.fromRGB(255, 220, 120), Taper = true, LightEmission = 1,
				Light = { Color = Color3.fromRGB(255, 140, 40), Brightness = 1.6, Range = 11 } } },
		{ Id = "trail_starlight", Name = "Starlight Tail", Category = "Trail", Rarity = "Legendary",
			Color = Color3.fromRGB(255, 235, 140),
			Colors = { Color3.fromRGB(255, 255, 255), Color3.fromRGB(255, 230, 120), Color3.fromRGB(255, 190, 60) },
			Visual = { Lifetime = 1.8, Core = Color3.fromRGB(255, 255, 255), Taper = true, LightEmission = 1,
				Light = { Color = Color3.fromRGB(255, 225, 120), Brightness = 1.4, Range = 10 } } },

		-- Mythic: the rarest rollable drops in the game - unmistakable.
		-- (Mythic ribbons also ride taller automatically, and Sparkle sheds
		-- drifting shards behind the runner - trail identity you can follow
		-- up the whole staircase.)
		{ Id = "trail_void", Name = "Void Ribbon", Category = "Trail", Rarity = "Mythic",
			Color = Color3.fromRGB(190, 70, 255),
			Colors = { Color3.fromRGB(10, 5, 25), Color3.fromRGB(120, 30, 200), Color3.fromRGB(255, 70, 220) },
			Visual = { Lifetime = 2.4, Core = Color3.fromRGB(255, 190, 255), Taper = true, LightEmission = 1,
				Sparkle = Color3.fromRGB(255, 170, 255),
				Light = { Color = Color3.fromRGB(200, 80, 255), Brightness = 2, Range = 13 } } },
		{ Id = "trail_supernova", Name = "Supernova Ribbon", Category = "Trail", Rarity = "Mythic",
			Color = Color3.fromRGB(255, 210, 80),
			Colors = { Color3.fromRGB(255, 255, 255), Color3.fromRGB(255, 220, 90), Color3.fromRGB(255, 110, 40), Color3.fromRGB(255, 60, 90) },
			Visual = { Lifetime = 2.2, Core = Color3.fromRGB(255, 255, 255), Taper = true, LightEmission = 1,
				Sparkle = Color3.fromRGB(255, 235, 160),
				Light = { Color = Color3.fromRGB(255, 200, 90), Brightness = 2.2, Range = 14 } } },

		-- =============================================================
		-- AURAS
		-- =============================================================
		-- Common: gentle single-color ambience.
		{ Id = "aura_frost", Name = "Frost Aura", Category = "Aura", Rarity = "Common", Color = Color3.fromRGB(160, 220, 255) },
		{ Id = "aura_ember", Name = "Ember Aura", Category = "Aura", Rarity = "Common", Color = Color3.fromRGB(255, 110, 40) },
		{ Id = "aura_leaf", Name = "Leaf Aura", Category = "Aura", Rarity = "Common", Color = Color3.fromRGB(110, 220, 90) },
		{ Id = "aura_spark", Name = "Spark Aura", Category = "Aura", Rarity = "Common", Color = Color3.fromRGB(255, 240, 140),
			Visual = { Size = 0.3, Rate = 14, Speed = { 2, 4 } } },

		-- Rare: motion identity - each one MOVES differently.
		{ Id = "aura_gold", Name = "Golden Aura", Category = "Aura", Rarity = "Rare",
			Color = Color3.fromRGB(255, 200, 60),
			Visual = { Rate = 14, LightEmission = 0.9 } },
		{ Id = "aura_tide", Name = "Tidal Aura", Category = "Aura", Rarity = "Rare",
			Color = Color3.fromRGB(70, 170, 255),
			Colors = { Color3.fromRGB(120, 220, 255), Color3.fromRGB(40, 110, 230) },
			Visual = { Rate = 12, Rise = -3, Size = 0.6, Lifetime = { 1.2, 1.8 } } },
		{ Id = "aura_blossom", Name = "Blossom Aura", Category = "Aura", Rarity = "Rare",
			Color = Color3.fromRGB(255, 150, 200),
			Colors = { Color3.fromRGB(255, 170, 210), Color3.fromRGB(255, 235, 245) },
			Visual = { Rate = 10, Rise = 1.5, Speed = { 0.8, 1.8 }, Lifetime = { 1.6, 2.4 } } },
		{ Id = "aura_static", Name = "Static Aura", Category = "Aura", Rarity = "Rare",
			Color = Color3.fromRGB(150, 220, 255),
			Visual = { Rate = 18, Size = 0.25, Speed = { 4, 7 }, Lifetime = { 0.4, 0.8 }, LightEmission = 1 } },

		-- Epic: layered emitters and real light.
		{ Id = "aura_phantom", Name = "Phantom Aura", Category = "Aura", Rarity = "Epic",
			Color = Color3.fromRGB(160, 90, 255),
			Colors = { Color3.fromRGB(120, 50, 220), Color3.fromRGB(40, 20, 80) },
			Visual = { Rate = 12, Rise = -2, Size = 0.7, Lifetime = { 1.4, 2 },
				Light = { Color = Color3.fromRGB(150, 80, 255), Brightness = 0.8, Range = 8 } } },
		{ Id = "aura_magma", Name = "Magma Aura", Category = "Aura", Rarity = "Epic",
			Color = Color3.fromRGB(255, 100, 30),
			Colors = { Color3.fromRGB(255, 200, 80), Color3.fromRGB(230, 60, 20) },
			Visual = { Rate = 12, Size = 0.6, LightEmission = 1,
				Light = { Color = Color3.fromRGB(255, 120, 40), Brightness = 1, Range = 9 },
				Extra = { { Colors = { Color3.fromRGB(255, 255, 180) }, Rate = 5, Size = 0.2, Speed = { 4, 6 }, Lifetime = { 0.5, 0.9 } } } } },
		{ Id = "aura_winter", Name = "Winterveil Aura", Category = "Aura", Rarity = "Epic",
			Color = Color3.fromRGB(200, 235, 255),
			Colors = { Color3.fromRGB(255, 255, 255), Color3.fromRGB(150, 210, 255) },
			Visual = { Rate = 12, Rise = -1.5, Speed = { 0.6, 1.6 }, Lifetime = { 1.8, 2.6 }, Twinkle = true } },
		{ Id = "aura_fireflies", Name = "Firefly Aura", Category = "Aura", Rarity = "Epic",
			Color = Color3.fromRGB(220, 255, 120),
			Visual = { Rate = 7, Size = 0.25, Speed = { 0.5, 1.2 }, Lifetime = { 2.5, 3.5 }, Rise = 0.5, LightEmission = 1,
				Light = { Color = Color3.fromRGB(210, 255, 130), Brightness = 0.7, Range = 7 } } },

		-- Legendary: dense, luminous, layered - reads across the lobby. Each
		-- one now also owns ONE structural feature (a real halo, orbiting
		-- arcs...) so they're recognizable by SHAPE, not just palette.
		{ Id = "aura_halo", Name = "Halo Aura", Category = "Aura", Rarity = "Legendary",
			Color = Color3.fromRGB(255, 220, 90),
			Colors = { Color3.fromRGB(255, 255, 220), Color3.fromRGB(255, 200, 60) },
			Visual = { Rate = 16, Size = 0.5, LightEmission = 1, Twinkle = true,
				-- The name made a promise: an actual glowing ring hovering
				-- over the head.
				Halo = { Height = 3.3, Rate = 10, Size = 0.28, Speed = { 0.1, 0.35 }, Lifetime = { 0.9, 1.5 } },
				Light = { Color = Color3.fromRGB(255, 220, 110), Brightness = 1.4, Range = 11 } } },
		{ Id = "aura_storm", Name = "Stormheart Aura", Category = "Aura", Rarity = "Legendary",
			Color = Color3.fromRGB(120, 200, 255),
			Colors = { Color3.fromRGB(230, 245, 255), Color3.fromRGB(70, 150, 255) },
			Visual = { Rate = 14, Size = 0.4, Speed = { 3, 6 }, Lifetime = { 0.6, 1.2 }, LightEmission = 1,
				-- Fast white arcs whipping around the chest - orbiting
				-- electrons, unmistakable in motion.
				Sweep = { Period = 1.6, Height = 1, Rate = 12, Size = 0.2, Speed = { 4, 5 }, Lifetime = { 0.35, 0.5 },
					Colors = { Color3.fromRGB(255, 255, 255) } },
				Light = { Color = Color3.fromRGB(140, 200, 255), Brightness = 1.3, Range = 10 },
				Extra = { { Colors = { Color3.fromRGB(255, 255, 255) }, Rate = 6, Size = 0.15, Speed = { 6, 9 }, Lifetime = { 0.3, 0.5 } } } } },
		{ Id = "aura_bloodmoon", Name = "Bloodmoon Aura", Category = "Aura", Rarity = "Legendary",
			Color = Color3.fromRGB(255, 60, 70),
			Colors = { Color3.fromRGB(255, 90, 90), Color3.fromRGB(120, 10, 30) },
			Visual = { Rate = 15, Rise = -2.5, Size = 0.65, Lifetime = { 1.4, 2 },
				-- A slow crimson orbit circling low while the veil sinks -
				-- the moon around the eclipse.
				Sweep = { Period = 4.5, Height = 0.2, Rate = 8, Size = 0.3, Speed = { 2.4, 3 }, Lifetime = { 0.8, 1.1 } },
				Light = { Color = Color3.fromRGB(255, 60, 70), Brightness = 1.2, Range = 10 } } },
		{ Id = "aura_celestial", Name = "Celestial Aura", Category = "Aura", Rarity = "Legendary",
			Color = Color3.fromRGB(190, 220, 255),
			Colors = { Color3.fromRGB(255, 255, 255), Color3.fromRGB(160, 200, 255), Color3.fromRGB(120, 140, 255) },
			Visual = { Rate = 12, Rise = 2, Speed = { 1, 2 }, Lifetime = { 1.8, 2.6 }, Twinkle = true, LightEmission = 1,
				-- A crown of slow white stars floating overhead.
				Halo = { Height = 3.4, Rate = 8, Size = 0.2, Speed = { 0.05, 0.3 }, Lifetime = { 1.2, 2 },
					Colors = { Color3.fromRGB(255, 255, 255) } },
				Light = { Color = Color3.fromRGB(190, 215, 255), Brightness = 1.2, Range = 10 } } },

		-- Mythic: the showpieces. Base rates are deliberately TRIMMED here -
		-- the particle budget moved into structure (spiral arms, coronas)
		-- because shape reads as premium where raw density reads as noise.
		{ Id = "aura_galaxy", Name = "Galaxy Aura", Category = "Aura", Rarity = "Mythic",
			Color = Color3.fromRGB(170, 90, 255),
			Colors = { Color3.fromRGB(90, 60, 255), Color3.fromRGB(200, 80, 255), Color3.fromRGB(255, 120, 220) },
			Visual = { Rate = 14, Size = 0.55, Rise = 1, Lifetime = { 1.6, 2.4 }, LightEmission = 1, Twinkle = true,
				-- The spiral arm: a rotating violet-pink jet sweeping around
				-- the wearer. THE galaxy read.
				Sweep = { Period = 2.8, Height = 0.6, Rate = 16, Size = 0.3, Speed = { 4.5, 5.5 }, Lifetime = { 0.9, 1.3 } },
				Light = { Color = Color3.fromRGB(180, 100, 255), Brightness = 1.8, Range = 13 },
				Extra = { { Colors = { Color3.fromRGB(255, 255, 255) }, Rate = 8, Size = 0.12, Speed = { 0.4, 1 }, Lifetime = { 2, 3 } } } } },
		{ Id = "aura_phoenix", Name = "Phoenix Aura", Category = "Aura", Rarity = "Mythic",
			Color = Color3.fromRGB(255, 130, 30),
			Colors = { Color3.fromRGB(255, 240, 150), Color3.fromRGB(255, 140, 30), Color3.fromRGB(220, 40, 40) },
			Visual = { Rate = 16, Size = 0.6, Rise = 5, Speed = { 2, 4 }, Lifetime = { 1, 1.6 }, LightEmission = 1,
				-- Wings of fire: fast golden arcs circling the shoulders
				-- while the ember column rises.
				Sweep = { Period = 1.8, Height = 1.4, Rate = 14, Size = 0.26, Speed = { 5, 6 }, Lifetime = { 0.5, 0.8 },
					Colors = { Color3.fromRGB(255, 220, 110) } },
				Light = { Color = Color3.fromRGB(255, 150, 50), Brightness = 2, Range = 14 },
				Extra = { { Colors = { Color3.fromRGB(255, 215, 90) }, Rate = 9, Size = 0.2, Speed = { 5, 8 }, Lifetime = { 0.5, 0.9 }, Rise = 6 } } } },
		{ Id = "aura_eclipse", Name = "Eclipse Aura", Category = "Aura", Rarity = "Mythic",
			Color = Color3.fromRGB(255, 200, 70),
			Colors = { Color3.fromRGB(20, 15, 30), Color3.fromRGB(255, 200, 70) },
			Visual = { Rate = 14, Size = 0.7, Rise = 0.5, Speed = { 0.8, 1.6 }, Lifetime = { 1.8, 2.6 },
				-- The corona: a burning gold ring hanging above the dark veil.
				Halo = { Height = 3.4, Rate = 9, Size = 0.26, Speed = { 0.1, 0.4 }, Lifetime = { 1, 1.6 },
					Colors = { Color3.fromRGB(255, 210, 90) } },
				Light = { Color = Color3.fromRGB(255, 200, 80), Brightness = 1.8, Range = 13 },
				Extra = { { Colors = { Color3.fromRGB(255, 235, 160) }, Rate = 7, Size = 0.15, Speed = { 3, 5 }, Lifetime = { 0.4, 0.8 } } } } },

		-- =============================================================
		-- JUMP EFFECTS
		-- =============================================================
		{ Id = "jump_sparks", Name = "Spark Hop", Category = "JumpEffect", Rarity = "Common", Color = Color3.fromRGB(255, 240, 150) },
		{ Id = "jump_frost", Name = "Frost Hop", Category = "JumpEffect", Rarity = "Common", Color = Color3.fromRGB(150, 220, 255) },
		{ Id = "jump_puff", Name = "Cloud Puff", Category = "JumpEffect", Rarity = "Common", Color = Color3.fromRGB(240, 240, 245) },

		{ Id = "jump_ember", Name = "Ember Kick", Category = "JumpEffect", Rarity = "Rare",
			Color = Color3.fromRGB(255, 120, 40),
			Colors = { Color3.fromRGB(255, 200, 90), Color3.fromRGB(230, 70, 30) } },
		{ Id = "jump_bubbles", Name = "Bubble Bounce", Category = "JumpEffect", Rarity = "Rare",
			Color = Color3.fromRGB(120, 210, 255),
			Visual = { Count = 16, Size = 0.5, Speed = { 4, 9 }, Lifetime = { 0.6, 1 } } },
		{ Id = "jump_voltage", Name = "Voltage Leap", Category = "JumpEffect", Rarity = "Rare",
			Color = Color3.fromRGB(160, 230, 255),
			Visual = { Count = 18, Size = 0.4, Speed = { 12, 18 }, Lifetime = { 0.2, 0.35 } } },

		{ Id = "jump_shockwave", Name = "Shockwave Leap", Category = "JumpEffect", Rarity = "Epic",
			Color = Color3.fromRGB(200, 230, 255),
			Colors = { Color3.fromRGB(255, 255, 255), Color3.fromRGB(120, 190, 255) },
			Visual = { Count = 26, Size = 1.1, Speed = { 14, 20 }, Lifetime = { 0.3, 0.5 } } },
		{ Id = "jump_flame", Name = "Flame Launch", Category = "JumpEffect", Rarity = "Epic",
			Color = Color3.fromRGB(255, 110, 30),
			Colors = { Color3.fromRGB(255, 240, 140), Color3.fromRGB(255, 120, 30), Color3.fromRGB(190, 30, 30) },
			Visual = { Count = 24, Size = 0.9, Speed = { 8, 14 }, Lifetime = { 0.4, 0.7 } } },

		{ Id = "jump_thunder", Name = "Thunder Step", Category = "JumpEffect", Rarity = "Legendary",
			Color = Color3.fromRGB(255, 235, 120),
			Colors = { Color3.fromRGB(255, 255, 255), Color3.fromRGB(255, 230, 100) },
			Visual = { Count = 34, Size = 1, Speed = { 16, 24 }, Lifetime = { 0.25, 0.45 } } },
		{ Id = "jump_stardust", Name = "Stardust Step", Category = "JumpEffect", Rarity = "Legendary",
			Color = Color3.fromRGB(255, 225, 130),
			Colors = { Color3.fromRGB(255, 255, 255), Color3.fromRGB(255, 220, 110), Color3.fromRGB(200, 160, 255) },
			Visual = { Count = 30, Size = 0.7, Speed = { 6, 12 }, Lifetime = { 0.7, 1.1 } } },

		{ Id = "jump_nova", Name = "Nova Ascent", Category = "JumpEffect", Rarity = "Mythic",
			Color = Color3.fromRGB(255, 210, 90),
			Colors = { Color3.fromRGB(255, 255, 255), Color3.fromRGB(255, 220, 100), Color3.fromRGB(255, 90, 60) },
			Visual = { Count = 44, Size = 1.3, Speed = { 18, 28 }, Lifetime = { 0.35, 0.6 } } },

		-- =============================================================
		-- RESPAWN EFFECTS
		-- =============================================================
		{ Id = "respawn_spark", Name = "Spark Arrival", Category = "RespawnEffect", Rarity = "Common", Color = Color3.fromRGB(255, 240, 150) },
		{ Id = "respawn_frost", Name = "Frost Arrival", Category = "RespawnEffect", Rarity = "Common", Color = Color3.fromRGB(150, 220, 255) },
		{ Id = "respawn_puff", Name = "Puff Arrival", Category = "RespawnEffect", Rarity = "Common", Color = Color3.fromRGB(240, 240, 245) },

		{ Id = "respawn_ember", Name = "Ember Arrival", Category = "RespawnEffect", Rarity = "Rare",
			Color = Color3.fromRGB(255, 110, 40),
			Colors = { Color3.fromRGB(255, 200, 90), Color3.fromRGB(230, 70, 30) } },
		{ Id = "respawn_bloom", Name = "Bloom Arrival", Category = "RespawnEffect", Rarity = "Rare",
			Color = Color3.fromRGB(255, 160, 210),
			Visual = { Count = 22, Size = 0.8, Speed = { 6, 11 }, Lifetime = { 0.6, 1 } } },
		{ Id = "respawn_tide", Name = "Tide Arrival", Category = "RespawnEffect", Rarity = "Rare",
			Color = Color3.fromRGB(80, 180, 255),
			Colors = { Color3.fromRGB(140, 220, 255), Color3.fromRGB(40, 110, 230) } },

		{ Id = "respawn_ghost", Name = "Phantom Arrival", Category = "RespawnEffect", Rarity = "Epic",
			Color = Color3.fromRGB(160, 90, 255),
			Colors = { Color3.fromRGB(200, 150, 255), Color3.fromRGB(60, 30, 120) },
			Visual = { Count = 28, Size = 1, Speed = { 5, 9 }, Lifetime = { 0.8, 1.3 } } },
		{ Id = "respawn_storm", Name = "Storm Arrival", Category = "RespawnEffect", Rarity = "Epic",
			Color = Color3.fromRGB(140, 210, 255),
			Colors = { Color3.fromRGB(255, 255, 255), Color3.fromRGB(90, 170, 255) },
			Visual = { Count = 30, Size = 0.8, Speed = { 14, 20 }, Lifetime = { 0.3, 0.5 } } },

		{ Id = "respawn_aurora", Name = "Aurora Arrival", Category = "RespawnEffect", Rarity = "Legendary",
			Color = Color3.fromRGB(120, 255, 200),
			Colors = { Color3.fromRGB(120, 255, 200), Color3.fromRGB(120, 180, 255), Color3.fromRGB(200, 120, 255) },
			Visual = { Count = 36, Size = 1, Speed = { 8, 14 }, Lifetime = { 0.8, 1.2 } } },
		{ Id = "respawn_solar", Name = "Solar Arrival", Category = "RespawnEffect", Rarity = "Legendary",
			Color = Color3.fromRGB(255, 200, 70),
			Colors = { Color3.fromRGB(255, 255, 220), Color3.fromRGB(255, 190, 50) },
			Visual = { Count = 36, Size = 1.1, Speed = { 10, 18 }, Lifetime = { 0.5, 0.9 } } },

		{ Id = "respawn_genesis", Name = "Genesis Arrival", Category = "RespawnEffect", Rarity = "Mythic",
			Color = Color3.fromRGB(255, 235, 150),
			Colors = { Color3.fromRGB(255, 255, 255), Color3.fromRGB(255, 230, 120), Color3.fromRGB(140, 220, 255) },
			Visual = { Count = 50, Size = 1.3, Speed = { 14, 24 }, Lifetime = { 0.6, 1 } } },

		-- =============================================================
		-- VICTORY EFFECTS
		-- =============================================================
		{ Id = "victory_sparkle", Name = "Sparkle Burst", Category = "VictoryEffect", Rarity = "Common", Color = Color3.fromRGB(255, 255, 255) },
		{ Id = "victory_confetti", Name = "Confetti Pop", Category = "VictoryEffect", Rarity = "Common",
			Colors = { Color3.fromRGB(255, 90, 90), Color3.fromRGB(255, 220, 80), Color3.fromRGB(90, 220, 120), Color3.fromRGB(90, 160, 255) },
			Color = Color3.fromRGB(255, 220, 80) },
		{ Id = "victory_embers", Name = "Ember Finish", Category = "VictoryEffect", Rarity = "Common", Color = Color3.fromRGB(255, 130, 50) },

		{ Id = "victory_fireworks", Name = "Firework Storm", Category = "VictoryEffect", Rarity = "Rare",
			Color = Color3.fromRGB(255, 120, 200),
			Visual = { Rate = 110, Speed = { 14, 26 }, Lifetime = { 1, 1.8 } } },
		{ Id = "victory_frostburst", Name = "Frost Finale", Category = "VictoryEffect", Rarity = "Rare",
			Color = Color3.fromRGB(170, 230, 255),
			Colors = { Color3.fromRGB(255, 255, 255), Color3.fromRGB(120, 200, 255) } },
		{ Id = "victory_bloom", Name = "Petal Finale", Category = "VictoryEffect", Rarity = "Rare",
			Color = Color3.fromRGB(255, 160, 210),
			Visual = { Rate = 90, Speed = { 8, 14 }, Lifetime = { 1.5, 2.5 } } },

		{ Id = "victory_thunderclap", Name = "Thunderclap Finale", Category = "VictoryEffect", Rarity = "Epic",
			Color = Color3.fromRGB(160, 220, 255),
			Colors = { Color3.fromRGB(255, 255, 255), Color3.fromRGB(110, 190, 255) },
			Visual = { Rate = 140, Speed = { 20, 32 }, Lifetime = { 0.6, 1.2 } } },
		{ Id = "victory_inferno", Name = "Inferno Finale", Category = "VictoryEffect", Rarity = "Epic",
			Color = Color3.fromRGB(255, 110, 30),
			Colors = { Color3.fromRGB(255, 240, 140), Color3.fromRGB(255, 120, 30), Color3.fromRGB(200, 30, 30) },
			Visual = { Rate = 140, Speed = { 12, 22 }, Lifetime = { 1, 1.8 } } },

		{ Id = "victory_goldrain", Name = "Golden Rain", Category = "VictoryEffect", Rarity = "Legendary",
			Color = Color3.fromRGB(255, 215, 60),
			Colors = { Color3.fromRGB(255, 255, 220), Color3.fromRGB(255, 200, 40) },
			Visual = { Rate = 170, Speed = { 16, 28 }, Lifetime = { 1.2, 2 } } },
		{ Id = "victory_starshower", Name = "Star Shower", Category = "VictoryEffect", Rarity = "Legendary",
			Color = Color3.fromRGB(220, 235, 255),
			Colors = { Color3.fromRGB(255, 255, 255), Color3.fromRGB(170, 200, 255), Color3.fromRGB(255, 230, 140) },
			Visual = { Rate = 170, Speed = { 14, 26 }, Lifetime = { 1.4, 2.2 } } },

		{ Id = "victory_supernova", Name = "Supernova Finale", Category = "VictoryEffect", Rarity = "Mythic",
			Color = Color3.fromRGB(255, 210, 80),
			Colors = { Color3.fromRGB(255, 255, 255), Color3.fromRGB(255, 220, 90), Color3.fromRGB(255, 110, 40), Color3.fromRGB(255, 60, 120) },
			Visual = { Rate = 220, Speed = { 22, 38 }, Lifetime = { 1, 1.8 } } },

		-- =============================================================
		-- TITLES (text under your name on the overhead tag)
		-- =============================================================
		{ Id = "title_speedster", Name = "Speedster", Category = "Title", Rarity = "Common" },
		{ Id = "title_climber", Name = "Climber", Category = "Title", Rarity = "Common" },
		{ Id = "title_rookie", Name = "Rookie", Category = "Title", Rarity = "Common" },
		{ Id = "title_daredevil", Name = "Daredevil", Category = "Title", Rarity = "Common" },
		{ Id = "title_stepmaster", Name = "Step Master", Category = "Title", Rarity = "Common" },
		{ Id = "title_cloudchaser", Name = "Cloud Chaser", Category = "Title", Rarity = "Common" },

		{ Id = "title_lucky", Name = "Lucky", Category = "Title", Rarity = "Rare", TitleColor = Color3.fromRGB(110, 230, 130) },
		{ Id = "title_trailblazer", Name = "Trailblazer", Category = "Title", Rarity = "Rare", TitleColor = Color3.fromRGB(255, 140, 60) },
		{ Id = "title_skyrunner", Name = "Sky Runner", Category = "Title", Rarity = "Rare", TitleColor = Color3.fromRGB(120, 200, 255) },
		{ Id = "title_stairslayer", Name = "Stair Slayer", Category = "Title", Rarity = "Rare", TitleColor = Color3.fromRGB(255, 90, 90) },
		{ Id = "title_untouchable", Name = "Untouchable", Category = "Title", Rarity = "Rare", TitleColor = Color3.fromRGB(200, 210, 235) },

		{ Id = "title_champion", Name = "Champion", Category = "Title", Rarity = "Epic",
			TitleGradient = { Color3.fromRGB(255, 230, 130), Color3.fromRGB(255, 170, 40) } },
		{ Id = "title_stormrider", Name = "Storm Rider", Category = "Title", Rarity = "Epic",
			TitleGradient = { Color3.fromRGB(220, 240, 255), Color3.fromRGB(90, 170, 255) } },
		{ Id = "title_gravitydefier", Name = "Gravity Defier", Category = "Title", Rarity = "Epic",
			TitleGradient = { Color3.fromRGB(210, 160, 255), Color3.fromRGB(120, 60, 220) } },
		{ Id = "title_summitseeker", Name = "Summit Seeker", Category = "Title", Rarity = "Epic",
			TitleGradient = { Color3.fromRGB(160, 255, 210), Color3.fromRGB(40, 180, 140) } },

		{ Id = "title_legend", Name = "Legend", Category = "Title", Rarity = "Legendary",
			TitleGradient = { Color3.fromRGB(255, 255, 255), Color3.fromRGB(255, 200, 40) } },
		{ Id = "title_apex", Name = "Apex", Category = "Title", Rarity = "Legendary",
			TitleGradient = { Color3.fromRGB(255, 120, 120), Color3.fromRGB(180, 20, 40) } },
		{ Id = "title_kingofclimb", Name = "King of the Climb", Category = "Title", Rarity = "Legendary",
			TitleGradient = { Color3.fromRGB(255, 225, 120), Color3.fromRGB(255, 160, 30) } },
		{ Id = "title_ascended", Name = "The Ascended", Category = "Title", Rarity = "Legendary",
			TitleGradient = { Color3.fromRGB(255, 255, 255), Color3.fromRGB(140, 200, 255) } },

		{ Id = "title_chosen", Name = "⚡ Chosen One ⚡", Category = "Title", Rarity = "Mythic",
			TitleGradient = { Color3.fromRGB(255, 255, 255), Color3.fromRGB(255, 220, 80), Color3.fromRGB(255, 120, 40) } },
		{ Id = "title_stairgod", Name = "👑 Stair God 👑", Category = "Title", Rarity = "Mythic",
			TitleGradient = { Color3.fromRGB(255, 230, 120), Color3.fromRGB(255, 90, 160), Color3.fromRGB(180, 90, 255) } },

		-- =============================================================
		-- NAME COLORS (your username on the overhead tag)
		-- =============================================================
		{ Id = "name_sky", Name = "Sky Name", Category = "NameColor", Rarity = "Common", Color = Color3.fromRGB(120, 190, 255) },
		{ Id = "name_crimson", Name = "Crimson Name", Category = "NameColor", Rarity = "Common", Color = Color3.fromRGB(230, 70, 60) },
		{ Id = "name_lime", Name = "Lime Name", Category = "NameColor", Rarity = "Common", Color = Color3.fromRGB(150, 240, 90) },
		{ Id = "name_tangerine", Name = "Tangerine Name", Category = "NameColor", Rarity = "Common", Color = Color3.fromRGB(255, 160, 60) },
		{ Id = "name_lavender", Name = "Lavender Name", Category = "NameColor", Rarity = "Common", Color = Color3.fromRGB(200, 170, 255) },

		{ Id = "name_gold", Name = "Gold Name", Category = "NameColor", Rarity = "Rare", Color = Color3.fromRGB(255, 200, 40) },
		{ Id = "name_rose", Name = "Rose Name", Category = "NameColor", Rarity = "Rare", Color = Color3.fromRGB(255, 120, 170) },
		{ Id = "name_aqua", Name = "Aqua Name", Category = "NameColor", Rarity = "Rare", Color = Color3.fromRGB(80, 230, 220) },
		{ Id = "name_violet", Name = "Violet Name", Category = "NameColor", Rarity = "Rare", Color = Color3.fromRGB(170, 100, 255) },

		-- Epic and up are GRADIENTS - visibly a class above flat colors.
		{ Id = "name_sunset", Name = "Sunset Name", Category = "NameColor", Rarity = "Epic",
			Color = Color3.fromRGB(255, 140, 90),
			Gradient = { Color3.fromRGB(255, 180, 60), Color3.fromRGB(255, 90, 140) } },
		{ Id = "name_ocean", Name = "Ocean Name", Category = "NameColor", Rarity = "Epic",
			Color = Color3.fromRGB(70, 190, 255),
			Gradient = { Color3.fromRGB(80, 230, 220), Color3.fromRGB(50, 120, 255) } },
		{ Id = "name_toxic", Name = "Toxic Name", Category = "NameColor", Rarity = "Epic",
			Color = Color3.fromRGB(150, 255, 70),
			Gradient = { Color3.fromRGB(220, 255, 120), Color3.fromRGB(60, 200, 60) } },
		{ Id = "name_amethyst", Name = "Amethyst Name", Category = "NameColor", Rarity = "Epic",
			Color = Color3.fromRGB(190, 110, 255),
			Gradient = { Color3.fromRGB(230, 170, 255), Color3.fromRGB(130, 50, 220) } },

		{ Id = "name_royal", Name = "Royal Name", Category = "NameColor", Rarity = "Legendary",
			Color = Color3.fromRGB(255, 220, 100),
			Gradient = { Color3.fromRGB(255, 255, 255), Color3.fromRGB(255, 210, 60), Color3.fromRGB(255, 160, 20) } },
		{ Id = "name_frostfire", Name = "Frostfire Name", Category = "NameColor", Rarity = "Legendary",
			Color = Color3.fromRGB(160, 220, 255),
			Gradient = { Color3.fromRGB(120, 210, 255), Color3.fromRGB(255, 255, 255), Color3.fromRGB(255, 150, 70) } },
		{ Id = "name_dragon", Name = "Dragon Name", Category = "NameColor", Rarity = "Legendary",
			Color = Color3.fromRGB(255, 110, 50),
			Gradient = { Color3.fromRGB(255, 70, 50), Color3.fromRGB(255, 170, 40), Color3.fromRGB(255, 230, 120) } },

		{ Id = "name_galaxy", Name = "Galaxy Name", Category = "NameColor", Rarity = "Mythic",
			Color = Color3.fromRGB(170, 110, 255),
			Gradient = { Color3.fromRGB(90, 90, 255), Color3.fromRGB(200, 90, 255), Color3.fromRGB(255, 120, 220), Color3.fromRGB(140, 200, 255) } },
		{ Id = "name_midas", Name = "Midas Name", Category = "NameColor", Rarity = "Mythic",
			Color = Color3.fromRGB(255, 210, 70),
			Gradient = { Color3.fromRGB(255, 245, 200), Color3.fromRGB(255, 200, 40), Color3.fromRGB(200, 130, 20), Color3.fromRGB(255, 230, 130) } },

		-- =============================================================
		-- EXCLUSIVE (Rarity = "Exclusive": can NEVER be rolled - granted
		-- only through the Admin Panel. Owner/dev/playtester/creator
		-- recognition and future event rewards.)
		-- =============================================================
		{ Id = "title_owner", Name = "👑 OWNER", Category = "Title", Rarity = "Exclusive",
			TitleGradient = { Color3.fromRGB(255, 255, 255), Color3.fromRGB(255, 210, 60) } },
		{ Id = "title_developer", Name = "🛠️ Developer", Category = "Title", Rarity = "Exclusive",
			TitleGradient = { Color3.fromRGB(140, 255, 220), Color3.fromRGB(40, 180, 200) } },
		-- Every Exclusive title is a gradient: flat color on the tier that
		-- gets the full badge treatment (display font, glow, underline) read
		-- as unfinished next to its peers.
		{ Id = "title_playtester", Name = "🧪 Playtester", Category = "Title", Rarity = "Exclusive",
			TitleGradient = { Color3.fromRGB(190, 255, 200), Color3.fromRGB(255, 255, 255), Color3.fromRGB(90, 220, 140) } },
		{ Id = "title_contributor", Name = "🤝 Contributor", Category = "Title", Rarity = "Exclusive",
			TitleGradient = { Color3.fromRGB(255, 225, 150), Color3.fromRGB(255, 255, 255), Color3.fromRGB(255, 165, 70) } },
		{ Id = "title_creator", Name = "🎬 Content Creator", Category = "Title", Rarity = "Exclusive",
			TitleGradient = { Color3.fromRGB(255, 120, 120), Color3.fromRGB(255, 200, 90) } },
		{ Id = "name_prism", Name = "Prism Name", Category = "NameColor", Rarity = "Exclusive",
			Color = Color3.fromRGB(94, 255, 205),
			Gradient = { Color3.fromRGB(255, 255, 255), Color3.fromRGB(94, 255, 205), Color3.fromRGB(120, 200, 255) } },
		{ Id = "aura_crown", Name = "Crown Aura", Category = "Aura", Rarity = "Exclusive",
			Color = Color3.fromRGB(255, 225, 110),
			Colors = { Color3.fromRGB(255, 255, 255), Color3.fromRGB(255, 215, 70) },
			Visual = { Rate = 14, Size = 0.5, Rise = 2, LightEmission = 1, Twinkle = true,
				-- The crown itself: a dense, nearly-still cluster of white-gold
				-- points hovering right above the head. Nothing else in the
				-- game has this silhouette - that's the point of Exclusive.
				Halo = { Height = 3.5, Rate = 14, Size = 0.22, Speed = { 0.05, 0.25 }, Lifetime = { 1, 1.6 },
					Colors = { Color3.fromRGB(255, 255, 255), Color3.fromRGB(255, 215, 70) } },
				Light = { Color = Color3.fromRGB(255, 225, 120), Brightness = 2, Range = 13 } } },
		{ Id = "trail_founder", Name = "Founder Trail", Category = "Trail", Rarity = "Exclusive",
			Color = Color3.fromRGB(94, 255, 205),
			Colors = { Color3.fromRGB(255, 255, 255), Color3.fromRGB(94, 255, 205), Color3.fromRGB(40, 160, 190) },
			Visual = { Lifetime = 2.2, Core = Color3.fromRGB(255, 255, 255), Taper = true, LightEmission = 1,
				Sparkle = Color3.fromRGB(190, 255, 235),
				Light = { Color = Color3.fromRGB(94, 255, 205), Brightness = 1.8, Range = 12 } } },

		-- =============================================================
		-- GAMEPASS EXCLUSIVES - granted by GamepassService the moment
		-- ownership is known; never rollable, never admin-managed away
		-- from their pass. ExclusiveToPass names the GamepassConfig pass.
		-- =============================================================

		-- VIP set (gold, Legendary look)
		{ Id = "trail_vip", Name = "VIP Trail", Category = "Trail", Rarity = "Legendary", ExclusiveToPass = "VIP",
			Color = Color3.fromRGB(255, 215, 0),
			Colors = { Color3.fromRGB(255, 245, 180), Color3.fromRGB(255, 200, 20) },
			Visual = { Lifetime = 1.6, Core = Color3.fromRGB(255, 255, 255), Taper = true, LightEmission = 1,
				Light = { Color = Color3.fromRGB(255, 220, 90), Brightness = 1.2, Range = 9 } } },
		{ Id = "aura_vip", Name = "VIP Aura", Category = "Aura", Rarity = "Legendary", ExclusiveToPass = "VIP",
			Color = Color3.fromRGB(255, 215, 0),
			Visual = { Rate = 16, LightEmission = 1, Twinkle = true,
				Light = { Color = Color3.fromRGB(255, 220, 90), Brightness = 1.2, Range = 10 } } },
		{ Id = "title_vip", Name = "VIP", Category = "Title", Rarity = "Legendary", ExclusiveToPass = "VIP",
			TitleGradient = { Color3.fromRGB(255, 255, 255), Color3.fromRGB(255, 210, 50) } },
		-- Gradient like every other Legendary name (flat gold read a tier
		-- below the free Legendary names players could roll).
		{ Id = "name_vipgold", Name = "VIP Gold Name", Category = "NameColor", Rarity = "Legendary", ExclusiveToPass = "VIP",
			Color = Color3.fromRGB(255, 215, 0),
			Gradient = { Color3.fromRGB(255, 245, 190), Color3.fromRGB(255, 205, 40), Color3.fromRGB(255, 165, 20) } },

		-- Rainbow Cosmetic Pack (the "SpecialEffects" gamepass): Mythic
		-- rarity, but ONLY obtainable through the pass - deliberately absent
		-- from every Lucky Roll pool. Rainbow = true renders the full
		-- spectrum in every category with zero per-effect code.
		{ Id = "trail_rainbow", Name = "Rainbow Trail", Category = "Trail", Rarity = "Mythic", Rainbow = true, ExclusiveToPass = "SpecialEffects",
			Visual = { Lifetime = 1.8, Taper = true, LightEmission = 1, Sparkle = true } },
		-- Paid Mythic aura: it used to run on bare defaults (Rate 10, no
		-- light) and read WEAKER than free Epics - now it carries the full
		-- Mythic kit including a rainbow spiral arm.
		{ Id = "aura_rainbow", Name = "Rainbow Aura", Category = "Aura", Rarity = "Mythic", Rainbow = true, ExclusiveToPass = "SpecialEffects",
			Visual = { Rate = 14, Size = 0.5, Rise = 1.2, Lifetime = { 1.4, 2 }, LightEmission = 1, Twinkle = true,
				Sweep = { Period = 2.2, Height = 0.8, Rate = 16, Size = 0.28, Speed = { 4.5, 5.5 }, Lifetime = { 0.8, 1.1 } },
				Light = { Color = Color3.fromRGB(255, 235, 255), Brightness = 1.6, Range = 12 } } },
		{ Id = "jump_rainbow", Name = "Rainbow Jump", Category = "JumpEffect", Rarity = "Mythic", Rainbow = true, ExclusiveToPass = "SpecialEffects" },
		{ Id = "respawn_rainbow", Name = "Rainbow Respawn", Category = "RespawnEffect", Rarity = "Mythic", Rainbow = true, ExclusiveToPass = "SpecialEffects" },
		{ Id = "victory_rainbow", Name = "Rainbow Burst", Category = "VictoryEffect", Rarity = "Mythic", Rainbow = true, ExclusiveToPass = "SpecialEffects" },
		{ Id = "name_rainbow", Name = "Rainbow Name", Category = "NameColor", Rarity = "Mythic", Rainbow = true, ExclusiveToPass = "SpecialEffects" },

		-- =============================================================
		-- TROLL ITEMS (Category "Troll") - the Slap Hands. NOT visual
		-- cosmetics: the equipped one becomes a real race-scoped TOOL,
		-- handed out by SlapHandService when a race starts and removed
		-- when it ends. Combat stats (cooldown, knockback, hit range)
		-- live in SlapHandConfig under the same Id.
		--
		-- Rollable = false: NEVER in any Lucky Roll pool. Acquisition is
		--   slap_basic   - direct coin purchase (CoinPrice, the only item
		--                  in the game with one - bought from the
		--                  Inventory's TROLL tab over PurchaseWithCoins)
		--   slap_gold    - the "GoldSlapHand" gamepass (GamepassConfig)
		--   slap_rainbow - the "RainbowSlapHand" gamepass
		-- SubText replaces the category line on their Inventory rows.
		-- =============================================================
		{ Id = "slap_basic", Name = "Basic Slap Hand", Category = "Troll", Rarity = "Epic", Rollable = false,
			CoinPrice = 2000,
			SubText = "Permanent · 20s cooldown · standard knockback",
			Description = "Slap other racers off the staircase. Standard knockback with a 20-second cooldown. Available only during active matches.",
			Color = Color3.fromRGB(245, 245, 248) },
		{ Id = "slap_gold", Name = "Gold Slap Hand", Category = "Troll", Rarity = "Legendary", Rollable = false,
			ExclusiveToPass = "GoldSlapHand",
			SubText = "Permanent · 12.5s cooldown · stronger than Basic",
			Description = "A stronger premium Slap Hand with increased knockback and a 12.5-second cooldown. Available only during active matches.",
			Color = Color3.fromRGB(255, 200, 40) },
		{ Id = "slap_rainbow", Name = "Rainbow Slap Hand", Category = "Troll", Rarity = "Mythic", Rollable = false, Rainbow = true,
			ExclusiveToPass = "RainbowSlapHand",
			SubText = "Permanent · 5s cooldown · strongest Slap Hand",
			Description = "The ultimate Slap Hand. Maximum knockback with an extremely fast 5-second cooldown. Available only during active matches." },
	},
}
