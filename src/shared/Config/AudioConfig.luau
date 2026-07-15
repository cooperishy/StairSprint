-- Single source of truth for EVERY sound and music track in the game.
--
-- All AssetIds below were sourced from the Roblox Creator Store via its
-- public search API. Preference order: Roblox first-party audio (creator
-- "Roblox", the modern Roblox_UI_* pack), then official licensed library
-- partners (APMOfficial, ProSoundEffects, DistrokidOfficial), then verified
-- community creators. Each entry's comment records the exact asset name and
-- creator so any sound can be audited or swapped - replacing a sound is
-- still just pasting a different id.
--
-- AssetId = 0 means "no suitable asset found yet": that slot plays nothing
-- (silent no-op). There are deliberately NO legacy rbxasset:// fallbacks.
-- Sfx and MusicController each print one aggregated startup warning listing
-- any slot still at 0.
--
-- NOTE: these were chosen by name/creator/duration via the API - audition
-- them in Studio and swap any that don't fit. Volumes here are the final
-- mix; tune balance in this file, not in code.

return {
	-- Background music, one track per game state (all DistroKid/APM official
	-- library uploads). Race/RaceIntense swap live at the 30-seconds-left mark.
	-- Music sits well under the SFX (a background bed, not a lead) - keep
	-- these noticeably lower than the effect volumes below.
	MUSIC = {
		Lobby = { AssetId = 120997854357984, Volume = 0.18 }, -- "AdventureLand" (DistrokidOfficial, 192s) - upbeat
		Countdown = { AssetId = 135196144143650, Volume = 0.2 }, -- "Buried Stone" (DistrokidOfficial, 61s) - tense
		Race = { AssetId = 110520973603761, Volume = 0.25 }, -- "Drillbeat" (DistrokidOfficial, 107s) - energetic
		RaceIntense = { AssetId = 84525157474484, Volume = 0.28 }, -- "Reign of Chaos (Action Movie Drum Sounds)" (DistrokidOfficial, 30s)
		Winner = { AssetId = 1836473180, Volume = 0.35, Looped = false }, -- "Victory Fanfare 30" (APMOfficial, 34s)
	},

	-- Client-side one-shot effects (played via Sfx.Play).
	SFX = {
		-- UI (all from Roblox's own modern Roblox_UI_* pack, creator "Roblox")
		Hover = { AssetId = 15675032796, Volume = 0.08 }, -- Roblox_UI_Small_Click
		Click = { AssetId = 15675059323, Volume = 0.35 }, -- Roblox_UI_Bright_Click
		PanelOpen = { AssetId = 15675024286, Volume = 0.25 }, -- Roblox_UI_Whoosh_01
		PanelClose = { AssetId = 15675028888, Volume = 0.2 }, -- Roblox_UI_Whoosh_02
		Purchase = { AssetId = 15675016548, Volume = 0.4 }, -- Roblox_UI_Piano_Hello
		Equip = { AssetId = 15675046931, Volume = 0.3 }, -- Roblox_UI_Sweep
		Unequip = { AssetId = 15675075163, Volume = 0.3 }, -- Roblox_UI_Delete
		Error = { AssetId = 15675043410, Volume = 0.35 }, -- Roblox_UI_Tonal_Stinger
		Notification = { AssetId = 15675085146, Volume = 0.25 }, -- Roblox_UI_Indicator

		-- Gameplay
		CountdownBeep = { AssetId = 117751546358455, Volume = 0.35 }, -- "Countdown beep" (RealSant2848, 1s)
		Go = { AssetId = 99112868568933, Volume = 0.5 }, -- "Countdown End Beep" (jrain010110, 2s) - the higher final beep
		Winner = { AssetId = 1836473422, Volume = 0.5 }, -- "Victory Fanfare Sting" (APMOfficial, 10s)
		NoWinner = { AssetId = 9040342373, Volume = 0.4 }, -- "Game Over Sting 1" (APMOfficial, 7s)
		Teleport = { AssetId = 15674975792, Volume = 0.4 }, -- Roblox_UI_Whoosh_03
		Respawn = { AssetId = 15675012262, Volume = 0.3 }, -- Roblox_UI_Whoosh_04
		-- (No Death slot: the death sound was removed on purpose - respawns are
		-- ~1s, so a sting outlasted the death itself. The default Roblox death
		-- sound is muted in RoundController. Don't re-add one.)
		CoinGain = { AssetId = 15675055424, Volume = 0.2 }, -- Roblox_UI_Cute_Pop
		EventStart = { AssetId = 1843035179, Volume = 0.5 }, -- "Tremolo Stab" (APMOfficial, 5s)
		EventEnd = { AssetId = 15675081158, Volume = 0.25 }, -- Roblox_UI_Cute_Goodbye
		EventEpic = { AssetId = 9044902278, Volume = 0.5 }, -- "Graveyard Mystery - Sting 2" (APMOfficial, 4s)
		EventLegendary = { AssetId = 1835346794, Volume = 0.6 }, -- "Enter Mayhem Hits" (APMOfficial, 15s)
		Firework = { AssetId = 118238322532880, Volume = 0.35 }, -- "Firework Explode" (Panda New Year, 3s)
		Confetti = { AssetId = 90545833604265, Volume = 0.3 }, -- "scoreboard_confetti_explode_02" (tailsthehero10, 2s)
		DailyReward = { AssetId = 9067124098, Volume = 0.45 }, -- "victory fanfare sfx+" (darkenweb, 5s)

		-- UnlockFx celebrations. Both reuse assets already vetted above so the
		-- soundscape stays coherent; swap in dedicated stings here if wanted.
		Unlock = { AssetId = 9067124098, Volume = 0.45 }, -- roll/coin-pack unlock - same fanfare as DailyReward
		GamepassUnlock = { AssetId = 1836473422, Volume = 0.5 }, -- gamepass premium moment - "Victory Fanfare Sting" (APMOfficial, 10s), same as Winner

		-- Lucky Roll sequence (LuckyRollHud's reel + rarity reveals). All
		-- reuse assets already vetted above so the soundscape stays coherent;
		-- swap in dedicated slot-machine/drum-roll stings here anytime.
		RollStart = { AssetId = 15675024286, Volume = 0.3 }, -- Roblox_UI_Whoosh_01 (as PanelOpen)
		RollTick = { AssetId = 15675032796, Volume = 0.2 }, -- Roblox_UI_Small_Click (as Hover, louder) - the reel's passing-card tick
		RollLand = { AssetId = 15675059323, Volume = 0.45 }, -- Roblox_UI_Bright_Click (as Click) - the reel settling on the result
		RollEpic = { AssetId = 9044902278, Volume = 0.5 }, -- Epic reveal - "Graveyard Mystery - Sting 2" (as EventEpic)
		RollLegendary = { AssetId = 1835346794, Volume = 0.55 }, -- Legendary reveal - "Enter Mayhem Hits" (as EventLegendary)
		RollMythic = { AssetId = 1836473422, Volume = 0.55 }, -- Mythic reveal - "Victory Fanfare Sting" (as GamepassUnlock)
	},

	-- Server-side positional hazard/world sounds (played at the source by
	-- RNGEventService / StaircaseService).
	SERVER_SFX = {
		ExplosionBoom = { AssetId = 138533090376585, Volume = 0.7 }, -- "Explosion Blast Impact Boom" (0FFZ3TI, 3s)
		ThunderCrack = { AssetId = 5627482258, Volume = 0.6 }, -- "Thunder Strike Arsenal" (librashards, 3s)
		LavaRumble = { AssetId = 9112823563, Volume = 0.5, Looped = true }, -- "Lava Rumble 2 (SFX)" (ProSoundEffects, 60s loop)
		WindGust = { AssetId = 110536638811166, Volume = 0.35 }, -- "wind_gust" (Ragdoll Labs, 2s)
		IceCast = { AssetId = 9125611419, Volume = 0.5 }, -- "Ice Freeze Large Piece Crackles" (ProSoundEffects, 2s)
		MeteorImpact = { AssetId = 140615626179933, Volume = 0.5 }, -- "Mine explosion" (XBugerComBatataX, 1s)
		BoulderRoll = { AssetId = 9125876218, Volume = 0.5, Looped = true }, -- "Rock Scrape Deep Bouncy Drags Rumbling Clunk" (ProSoundEffects, 7s loop)
		SpikesPop = { AssetId = 9119747270, Volume = 0.4 }, -- "Sword In 2 (SFX)" (ProSoundEffects, 1s) - quick metallic blade shing
		Checkpoint = { AssetId = 4612374393, Volume = 0.45 }, -- "bling_diamond_pickup_2" (thienbao2109, 2s) - bright reward bling
		Milestone = { AssetId = 9067124098, Volume = 0.3 }, -- "victory fanfare sfx+" (darkenweb, 5s) - shared with the DailyReward client slot; different context
		StepCrumble = { AssetId = 102757491685632, Volume = 0.5 }, -- "terrain_destruction_smallrubble" (KaioCesarR, 3s)
		DebrisImpact = { AssetId = 9118608146, Volume = 0.5 }, -- "Rock Hits Rock On Rock Various Versions 8 (SFX)" (ProSoundEffects, 1s)
		ToxicBubbles = { AssetId = 9112752570, Volume = 0.4, Looped = true }, -- "Bubbles Dribble Small Bloops 1 (SFX)" (ProSoundEffects, 14s loop)

		-- Phase 2 events (sourced via the same toolbox API pass)
		-- Slap Hands (SlapHandService; positional, replicate to nearby racers)
		SlapSwing = { AssetId = 9120972444, Volume = 0.45 }, -- "Wood Whoosh Slicing Air Quick Swings 1 (SFX)" (ProSoundEffects, 1s) - quick air whoosh on every swing
		SlapImpact = { AssetId = 9114771792, Volume = 0.6 }, -- "Hand Slap Claps 3 (SFX)" (ProSoundEffects, 1s) - the classic open-palm slap, all three hands
		SlapImpactGold = { AssetId = 4612374495, Volume = 0.3 }, -- "bling_diamond_pickup_3" (thienbao2109, 2s) - subtle metallic bling layered under the Gold hand's slap
		SlapImpactRainbow = { AssetId = 3199238931, Volume = 0.3 }, -- "Pick_up_gem" (thienbao2109, 2s) - short magical chime layered under the Rainbow hand's slap

		WindLoop = { AssetId = 9125742262, Volume = 0.3, Looped = true }, -- "Plasma Trails Constant Airy Whooshing Windy (SFX)" (ProSoundEffects, 33s) - ambient roar on each racer during Wind Gusts
		TornadoRoar = { AssetId = 9125443744, Volume = 0.6, Looped = true }, -- "Clouds Swirl Swirling Steamy Rumble Churning (SFX)" (ProSoundEffects, 36s)
		EarthquakeRumble = { AssetId = 9112775181, Volume = 0.6, Looped = true }, -- "Earthquake Rumble 2 (SFX)" (ProSoundEffects, 49s)
		FireRoar = { AssetId = 2787093357, Volume = 0.55, Looped = true }, -- "forest fire" (Festivereinhard2, 44s) - the Fire Wall's blaze
	},
}
