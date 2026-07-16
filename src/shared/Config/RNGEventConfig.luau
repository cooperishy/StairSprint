-- Tunable values for the RNG Event System. No logic here.

return {
	-- Gap of calm between one event ending and the next one starting (the
	-- run loop is: wait interval -> run event for its Duration -> repeat).
	MIN_INTERVAL_SECONDS = 5,
	MAX_INTERVAL_SECONDS = 5,

	-- Step-targeting events pick from the steps within this many indices
	-- AHEAD of each active racer, not uniformly over the whole course -
	-- with 300+ steps, uniform picks almost never landed near anyone and
	-- the event was invisible. ~14 is about one flight.
	NEAR_PLAYER_RANGE = 14,

	-- Every event has a Rarity; its roll weight comes from RARITIES below.
	-- Weight is PER EVENT (an individual Common event is 10x as likely as
	-- the Legendary), so weights must be strictly decreasing up the tiers -
	-- Legendary briefly sat at 1.2, ABOVE Epic's 1, which made the single
	-- Legendary event more likely than any individual Epic event and it
	-- showed up constantly. ConflictGroup marks events that fight over the
	-- same global state - Chaos Mode never runs two events from the same
	-- group together.
	RARITIES = {
		Common = { Name = "COMMON", Color = Color3.fromRGB(120, 220, 120), Weight = 5 },
		Rare = { Name = "RARE", Color = Color3.fromRGB(90, 170, 255), Weight = 2.5 },
		Epic = { Name = "EPIC", Color = Color3.fromRGB(190, 120, 255), Weight = 1 },
		Legendary = { Name = "LEGENDARY", Color = Color3.fromRGB(255, 200, 40), Weight = 0.5 },
	},

	-- After a Legendary rolls naturally, the random picker suppresses
	-- Legendary-rarity events for this many subsequent rolls, so back-to-back
	-- Legendaries can't happen even at the RNG's worst. Admin ForceEvent /
	-- QueueNextEvent bypass the picker and are never suppressed.
	MIN_ROLLS_BETWEEN_LEGENDARY = 4,

	EVENTS = {
		-- Common
		{ Id = "Wind", Name = "Wind Gusts", Duration = 12, Rarity = "Common" },
		{ Id = "SpeedBoost", Name = "Speed Boost", Duration = 8, Rarity = "Common", ConflictGroup = "Speed" },
		{ Id = "SlowSpeed", Name = "Heavy Legs", Duration = 8, Rarity = "Common", ConflictGroup = "Speed" },
		-- Moon Jump absorbed the old separate Low Gravity event: it's now
		-- higher jumps AND floatier falls in one - which also puts it in the
		-- Gravity conflict group.
		{ Id = "JumpBoost", Name = "Moon Jump", Duration = 10, Rarity = "Common", ConflictGroup = "Gravity" },
		{ Id = "HighGravity", Name = "High Gravity", Duration = 10, Rarity = "Common", ConflictGroup = "Gravity" },
		{ Id = "IceStairs", Name = "Ice Stairs", Duration = 12, Rarity = "Common" },
		-- Rare
		{ Id = "FallingMeteors", Name = "Meteor Shower", Duration = 10, Rarity = "Rare" },
		{ Id = "LavaRising", Name = "Rising Lava", Duration = 20, Rarity = "Rare" },
		{ Id = "SpikeTraps", Name = "Spike Traps", Duration = 12, Rarity = "Rare" },
		{ Id = "GiantRollingObjects", Name = "Rolling Boulders", Duration = 10, Rarity = "Rare" },
		{ Id = "FakeStairs", Name = "Fake Stairs", Duration = 12, Rarity = "Rare" },
		{ Id = "MovingPlatforms", Name = "Moving Platforms", Duration = 12, Rarity = "Rare" },
		{ Id = "RandomObstacles", Name = "Spinning Blades", Duration = 10, Rarity = "Rare" },
		{ Id = "CrumblingSteps", Name = "Crumbling Steps", Duration = 12, Rarity = "Rare" },
		{ Id = "FallingDebris", Name = "Falling Debris", Duration = 10, Rarity = "Rare" },
		{ Id = "FireWall", Name = "Fire Wall", Duration = 18, Rarity = "Rare" },
		-- Epic
		{ Id = "LightningStrikes", Name = "Lightning Storm", Duration = 12, Rarity = "Epic" },
		{ Id = "ExplodingStairs", Name = "Exploding Stairs", Duration = 10, Rarity = "Epic" },
		{ Id = "Darkness", Name = "Darkness", Duration = 10, Rarity = "Epic" },
		{ Id = "ToxicCloud", Name = "Toxic Cloud", Duration = 14, Rarity = "Epic" },
		{ Id = "Tornado", Name = "Tornado", Duration = 14, Rarity = "Epic" },
		{ Id = "Earthquake", Name = "Earthquake", Duration = 12, Rarity = "Epic" },
		-- Legendary
		{ Id = "ChaosMode", Name = "Chaos Mode", Duration = 14, Rarity = "Legendary" },
	},

	-- Chaos Mode runs this many other events simultaneously (never two from
	-- the same ConflictGroup, never ChaosMode itself).
	CHAOS_MIN_EVENTS = 2,
	CHAOS_MAX_EVENTS = 3,

	NORMAL_GRAVITY = 196.2,
	HIGH_GRAVITY = 400,

	SPEED_BOOST_MULTIPLIER = 1.6,
	SLOW_SPEED_MULTIPLIER = 0.55,
	-- Moon Jump = jump multiplier + lowered gravity together. The old values
	-- (1.8x on top of gravity 60) would launch players clean over flights;
	-- these two are tuned as a pair.
	JUMP_BOOST_MULTIPLIER = 1.5, -- applied to both JumpPower and JumpHeight
	MOON_JUMP_GRAVITY = 110,

	ICE_FRICTION = 0.02,
	-- Surface friction is a FrictionWeight-weighted average between the two
	-- touching parts; a high weight makes the step's near-zero friction
	-- dominate the character's own, which is what actually makes it slippery.
	ICE_FRICTION_WEIGHT = 100,
	ICE_COLOR = Color3.fromRGB(180, 225, 255), -- pale blue tint while frozen

	NORMAL_BRIGHTNESS = 2.2, -- matches Lighting.Brightness in default.project.json (was 2 - post-event light was subtly wrong)
	-- Darkness is a real blackout: brightness, ambient AND OutdoorAmbient
	-- bottom out (ambient fill was what kept the old version readable), plus
	-- a hard camera-relative fog wall (below). World-space UI stays legible
	-- because every nameplate/marker sets LightInfluence 0; ScreenGuis are
	-- unaffected by Lighting entirely.
	DARKNESS_BRIGHTNESS = 0.05,
	NORMAL_AMBIENT = Color3.fromRGB(59, 59, 69), -- matches Lighting.Ambient in default.project.json
	DARKNESS_AMBIENT = Color3.fromRGB(6, 6, 10),
	-- OutdoorAmbient fills everything under open sky (the whole staircase),
	-- so it must bottom out too. Its normal value isn't declared in
	-- default.project.json - the handler captures it at Start and restores
	-- the captured value at Stop, so there's no NORMAL_ constant to drift.
	DARKNESS_OUTDOOR_AMBIENT = Color3.fromRGB(8, 8, 14),

	NORMAL_FOG_START = 0,
	NORMAL_FOG_END = 100000, -- Roblox's effective "no fog" default
	NORMAL_FOG_COLOR = Color3.fromRGB(192, 192, 192), -- Roblox's default FogColor
	-- Classic fog only renders while NO Atmosphere instance lives in
	-- Lighting - this game ships one (default.project.json), which is why
	-- the old values changed nothing. The Darkness handler unparents the
	-- scene Atmosphere for the duration and reparents the same instance
	-- after. Fog distances are CAMERA-relative: the default third-person
	-- camera floats ~11 studs behind the character, and one step is ~5-7
	-- studs of travel (STEP_DEPTH 3 + a 1-2.4 gap + 2 rise), so "you can
	-- only see about three steps ahead" = full fog at ~11 + ~17 = ~28 studs.
	FOG_START = 8, -- just past camera-to-character: your own character stays crisp
	FOG_END = 28, -- ~3 steps beyond the character, then a black wall
	FOG_COLOR = Color3.fromRGB(8, 8, 14),

	-- Wind blows in strong gusts with lulls between, each gust in a fresh
	-- random horizontal direction. A constant force was mostly cancelled by
	-- ground friction while walking; gusts land mid-stride and mid-jump.
	-- Force tuned down again for Phase 2 (1800 -> 1400): the event's presence
	-- now comes from the ambient roar + streaking particles, not raw shove.
	WIND_GUST_FORCE = 1400,
	WIND_GUST_SECONDS = 0.8,
	WIND_LULL_SECONDS = 1.2,
	WIND_STREAK_RATE = 40, -- per-player streak particles while a gust is on

	FAKE_STAIRS_COUNT = 6,
	FAKE_STAIRS_COLLAPSE_DELAY = 0.4, -- seconds after being stepped on before it drops out

	METEOR_COUNT = 14,
	METEOR_INTERVAL_SECONDS = 0.65,
	METEOR_SIZE = Vector3.new(4, 4, 4),
	METEOR_FALL_HEIGHT = 55, -- studs above the target step they spawn at
	METEOR_DROP_SPEED = 60, -- initial downward velocity so they arrive fast
	METEOR_TELEGRAPH_SECONDS = 1.2, -- red impact marker on the target step (~time to impact)

	-- Moving Platforms: each picked step gets its own motion - random travel
	-- distance/period, and some bob vertically instead of sliding sideways -
	-- so the section reads as a living machine rather than one metronome.
	MOVING_PLATFORM_COUNT = 7,
	MOVING_PLATFORM_DISTANCE_MIN = 4,
	MOVING_PLATFORM_DISTANCE_MAX = 7,
	MOVING_PLATFORM_PERIOD_MIN = 0.9,
	MOVING_PLATFORM_PERIOD_MAX = 1.5,
	MOVING_PLATFORM_VERTICAL_CHANCE = 0.35, -- this fraction bob up/down instead
	MOVING_PLATFORM_VERTICAL_DISTANCE = 1.5,
	MOVING_PLATFORM_COLOR = Color3.fromRGB(90, 200, 255), -- moving steps are tinted so players can read which ones travel

	LAVA_RISE_HEIGHT = 100, -- studs the lava plane climbs over the event's duration
	LAVA_START_BELOW_PLAYERS = 15, -- studs below the LOWEST racer that the lava begins at
	LAVA_DAMAGE = 25,
	LAVA_DAMAGE_COOLDOWN_SECONDS = 1,

	-- Spinning Blades: neon blades sweeping across steps at shin height.
	-- Non-collide + touch damage (an anchored colliding spinner just shoved
	-- players unpredictably); jump the sweep as it passes.
	RANDOM_OBSTACLE_COUNT = 6,
	RANDOM_OBSTACLE_SIZE = Vector3.new(9, 0.7, 0.7), -- spans the full wider step
	RANDOM_OBSTACLE_SPIN_DEGREES_PER_SECOND = 220,
	RANDOM_OBSTACLE_HEIGHT_ABOVE_STEP = 1.6,
	BLADE_DAMAGE = 15,
	BLADE_DAMAGE_COOLDOWN_SECONDS = 0.8,

	-- Exploding Stairs: a handful of steps pulse a warning, then explode
	-- (damage + the step vanishes until the event ends).
	EXPLODING_STAIRS_COUNT = 6,
	EXPLODING_STAIRS_WARNING_SECONDS = 2,
	EXPLODING_STAIRS_BLAST_RADIUS = 8,
	-- Damage is a FRACTION of the victim's Humanoid.MaxHealth - never a flat
	-- number, so 100-HP and 200-HP players both lose exactly half, and a
	-- full-health player can never be one-shot. The cooldown collapses
	-- Explosion.Hit's per-PART firing (a character is ~16 parts - unguarded,
	-- the old flat damage stacked ~16x into an instant kill) plus any
	-- simultaneous neighboring blasts into ONE hit per player.
	EXPLODING_STAIRS_DAMAGE_FRACTION = 0.5,
	EXPLODING_STAIRS_DAMAGE_COOLDOWN_SECONDS = 0.5,

	-- Giant Rolling Objects: spawned a few steps AHEAD of the lead racer so
	-- they tumble down through the whole pack. Faster cadence than v1 - the
	-- pack should be actively weaving, not dodging one ball per flight.
	ROLLING_OBJECT_COUNT = 6,
	ROLLING_OBJECT_INTERVAL_SECONDS = 1.4,
	ROLLING_OBJECT_SIZE = Vector3.new(6, 6, 6),
	ROLLING_OBJECT_LIFETIME_SECONDS = 12,
	ROLLING_SPAWN_AHEAD_STEPS = 8,

	-- Lightning Storm: a step flashes as a telegraph, then a bolt strikes it.
	-- Strikes now bias hard toward steps players are actually ON or about to
	-- take (the old uniform near-window almost never connected).
	LIGHTNING_INTERVAL_SECONDS = 0.9,
	LIGHTNING_WARNING_SECONDS = 0.8,
	LIGHTNING_DAMAGE = 25,
	LIGHTNING_RADIUS = 8, -- studs from the struck step's center
	LIGHTNING_PLAYER_BIAS = 0.65, -- chance a strike targets the tight window at a racer's feet
	LIGHTNING_HOT_RANGE = 4, -- that tight window: current step .. +N ahead
	LIGHTNING_TELEGRAPH_COLOR = Color3.fromRGB(255, 255, 120),

	-- Spike Traps: blade ridges now POP in cycles instead of sitting static -
	-- a short orange half-rise warns, then they spring to full height (only
	-- then do they hurt), hold, retract, repeat. Crossing them is a timing
	-- read, not a one-time toll.
	SPIKE_TRAP_COUNT = 6,
	SPIKE_SIZE = Vector3.new(9, 1.8, 1.2), -- one of the two wedges forming a ridge (spans the wider steps)
	SPIKE_DAMAGE = 15,
	SPIKE_DAMAGE_COOLDOWN_SECONDS = 0.8,
	SPIKE_WARNING_SECONDS = 0.6, -- half-risen, orange, harmless
	SPIKE_UP_SECONDS = 1.6, -- fully risen, red, damaging
	SPIKE_DOWN_SECONDS = 1.2, -- retracted between pops

	-- Crumbling Steps: steps crack (tint + shake), vanish briefly, return.
	-- Time-based, unlike Fake Stairs which trigger on touch.
	CRUMBLING_STEP_COUNT = 6,
	CRUMBLE_COLOR = Color3.fromRGB(90, 90, 90),
	CRUMBLE_SHAKE_SECONDS = 0.5,
	CRUMBLE_HIDDEN_SECONDS = 3,

	-- Falling Debris: heavy blocks that drop near racers and LIE on the
	-- stairs as brief obstacles (unlike meteors, which are fiery and bounce).
	-- A block that lands ON someone now hurts, and impacts kick up dust.
	DEBRIS_COUNT = 10,
	DEBRIS_INTERVAL_SECONDS = 1,
	DEBRIS_SIZE = Vector3.new(4, 4, 4),
	DEBRIS_FALL_HEIGHT = 50,
	DEBRIS_DROP_SPEED = 40,
	DEBRIS_LIFETIME_SECONDS = 5,
	DEBRIS_HIT_DAMAGE = 15, -- only while the block is still falling fast

	-- Toxic Cloud: a drifting damaging cloud that travels up the course.
	-- Bigger, denser, and meaner than v1 so its identity reads instantly.
	TOXIC_RADIUS = 12,
	TOXIC_DAMAGE = 8,
	TOXIC_DAMAGE_INTERVAL_SECONDS = 0.6,
	TOXIC_TRAVEL_STEPS = 20, -- how many step-indices ahead it drifts over its duration

	-- Tornado: a visible funnel that wanders up the course at a steady,
	-- readable pace. Inside PULL_RADIUS players are dragged toward the eye;
	-- inside THROW_RADIUS they're flung up and away (once per cooldown, so
	-- one mistake is one launch, not a blender).
	TORNADO_HEIGHT = 26,
	TORNADO_BASE_RADIUS = 4,
	TORNADO_TOP_RADIUS = 11,
	TORNADO_PULL_RADIUS = 26,
	TORNADO_PULL_FORCE = 2400,
	TORNADO_THROW_RADIUS = 7,
	TORNADO_THROW_FORCE = 14000,
	TORNADO_THROW_SECONDS = 0.25,
	TORNADO_THROW_COOLDOWN_SECONDS = 3,
	TORNADO_STEPS_PER_SECOND = 1.1, -- drift speed along the course, in step indices

	-- Earthquake: course-wide shaking (server jitters nearby steps; each
	-- client shakes its own camera), falling rocks, and brief collapses that
	-- open holes players must route around.
	QUAKE_WAVE_INTERVAL_SECONDS = 1.2, -- how often a jitter wave ripples the nearby steps
	QUAKE_SHAKE_OFFSET = 0.25, -- max studs of step displacement during a wave
	QUAKE_ROCK_INTERVAL_SECONDS = 1,
	QUAKE_ROCK_SIZE = Vector3.new(3, 3, 3),
	QUAKE_ROCK_FALL_HEIGHT = 45,
	QUAKE_COLLAPSE_INTERVAL_SECONDS = 3, -- every N seconds, a couple of steps give way...
	QUAKE_COLLAPSE_COUNT = 2,
	QUAKE_COLLAPSE_HIDDEN_SECONDS = 2, -- ...and return after this long
	QUAKE_CAMERA_MAGNITUDE = 0.5, -- client-side camera shake amplitude (EventController reads this)

	-- Fire Wall: a burning wall that ignites a few steps BEHIND the lowest
	-- racer and climbs the course at a fixed pace - stay ahead of it. It
	-- spawns smoldering (harmless, loud, unmistakable) for WARNING_SECONDS
	-- before igniting.
	FIREWALL_SIZE = Vector3.new(34, 24, 4),
	FIREWALL_START_BEHIND_STEPS = 10,
	FIREWALL_STEPS_PER_SECOND = 1.4,
	FIREWALL_WARNING_SECONDS = 2,
	FIREWALL_DAMAGE = 15,
	FIREWALL_DAMAGE_COOLDOWN_SECONDS = 0.7,
}
