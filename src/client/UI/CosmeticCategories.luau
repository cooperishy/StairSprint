-- Shared cosmetic-category display data for the Lucky Roll and Inventory
-- menus (and the Admin Panel's COSMETICS tab), so they always show identical
-- tabs and icons. Category Ids match ShopConfig item Categories (and
-- therefore the equip slots in PlayerData.Cosmetics.Equipped). Adding a
-- category = one entry in each table here + items in ShopConfig (+ a visual
-- applier in ShopService). The Lucky Roll menu skips the "All" tab - each
-- category is its own roll pool.

return {
	TABS = {
		{ Id = "All", Label = "ALL" },
		{ Id = "Trail", Label = "TRAILS" },
		{ Id = "Aura", Label = "AURAS" },
		{ Id = "JumpEffect", Label = "JUMP" },
		{ Id = "RespawnEffect", Label = "RESPAWN" },
		{ Id = "VictoryEffect", Label = "VICTORY" },
		{ Id = "Title", Label = "TITLES" },
		{ Id = "NameColor", Label = "COLORS" },
		-- Rollable = false: the Slap Hands are bought (coins/gamepass), never
		-- rolled, so the Lucky Roll menu skips this tab (LuckyRollService's
		-- pools exclude the items server-side too).
		{ Id = "Troll", Label = "TROLL", Rollable = false },
	},

	ICONS = {
		Trail = "💫",
		Aura = "✨",
		JumpEffect = "👟",
		RespawnEffect = "🔁",
		VictoryEffect = "🎆",
		Title = "🏷️",
		NameColor = "🎨",
		Troll = "✋",
	},

	-- Swatch gradient for items flagged Rainbow = true in ShopConfig (the
	-- Rainbow Cosmetic Pack) - the UI counterpart of ShopService's world-side
	-- rainbow ColorSequence.
	RAINBOW = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 70, 70)),
		ColorSequenceKeypoint.new(0.2, Color3.fromRGB(255, 170, 40)),
		ColorSequenceKeypoint.new(0.4, Color3.fromRGB(255, 240, 70)),
		ColorSequenceKeypoint.new(0.6, Color3.fromRGB(70, 230, 100)),
		ColorSequenceKeypoint.new(0.8, Color3.fromRGB(70, 160, 255)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(190, 90, 255)),
	}),
}
